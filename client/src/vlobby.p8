;
; vlobby: the Vapor Client, the program a player loads as "vapor": the
; lobby, on vapor_lobby and uilib.  The games on
; the left (on a screen of 40 columns: above, and the log below); with Return on one, a quick match in a room of it, and the
; list is the room's members (ok: ready; load: its game is loading; play;
; lost).  The log on the right, and under them the
; line to type in: chat, or a command.
;
;   The list is a menu.  Return on a game opens its page: what it is, in
;   the log, and play (a quick match), rooms (the open ones, to join one),
;   new room, scores, back.  In a room: start the game (load the file of
;   the game's name and hand the place over to it; the game comes back
;   here), leave the room.  A joystick does the same: up and down, fire
;   or right to choose, left for back (port 2 on the C64, the first
;   controller on the X16).
;
;   tab     the next of list, log and line
;   left    a step back in the menus (stop too)
;   f5, f7  in a room: start the game, leave the room
;   stop    on the list or the log, twice: leave vapor
;   f1      connect now (it tries by itself, after 2 seconds and then
;           after twice as long each time, up to a minute)
;   /name x     choose the name x
;   /pair       a pairing code, to claim this device on the web page
;
; At its first start it is a guest, and it keeps the device's credentials
; in the file "vapor.conf" on the disk it was loaded from, which also names
; the server: from then on it is that player.  /pair shows a code for the server's web page, where the
; player claims the device under a name and a password.
; Started again by a game (the restart record), it logs in with the
; ticket that the game left, and is in the room again.
;
%zeropage basicsafe
; JiffyDOS keeps the address of its function keys' texts in $b0/$b1, which
; basicsafe counts as free (the tape's): after the program, F1 gave rubbish
%zpreserved $b0,$b1
%import textio
%import diskio
%import strings
%import math
%import uilib
%import vapor_lobby
%import client_config
%import client_platform
%import client_agent

main {
    const ubyte GAMES = 8           ; the most it lists
    const ubyte WIDE = 26           ; a line of the list, with its 0
    const ubyte LIST_ROWS = 8       ; the list's height on a narrow screen, with its frame
    ; its name and version, as it says hello: the server compares them with
    ; the Vapor Client it has to download ("version" in its games.json), so
    ; the number goes up with every release
    str version = "vapor 0.8"
    str program = "vapor"           ; the file it is on the disk
    str oldfile = "vapor.old"       ; and the one it was before an update
    ; Where the games are.  A drive with directories: each game in one of
    ; its own, vpr/<game>/, and the list of what was downloaded in vpr;
    ; this program, its vapor.conf and the network's driver in the root.
    ; A drive without (a 1541): all of it side by side, as before 0.5.
    ; The program works in the root, and changes into a directory only
    ; for as long as it needs a file there: see enter().
    str home = "//:vapor"           ; this program from any directory; "vapor" on a drive without them
    uword home_at = &home
    str cd_root = "cd//"
    str cd_root2 = "cd:/"           ; x16emu's host file system does not take cd// inside a directory
    str cd_lib = "cd:vpr"
    bool dirs                       ; the drive has directories

    ; The colours, on a black screen: light blue for the frames and the bar
    ; at the top, cyan for what is pointed at (the keys' names, the prompt,
    ; the chosen entry of a list that does not have the keys), light grey
    ; for what is read.  In the log a line's first character says what it
    ; is, and gives it its colour: see log_tint().
    const ubyte C_FRAME = uilib.COLOR_LIGHT_BLUE
    const ubyte C_TEXT = uilib.COLOR_LIGHT_GRAY
    const ubyte C_POINT = uilib.COLOR_CYAN
    const ubyte C_TYPED = uilib.COLOR_WHITE
    const ubyte C_DIM = uilib.COLOR_GRAY
    const ubyte C_NOTICE = uilib.COLOR_YELLOW
    const ubyte C_WRONG = uilib.COLOR_PINK
    const ubyte C_ON = uilib.COLOR_GREEN
    const ubyte C_OFF = uilib.COLOR_RED
    uilib.Style style = [uilib.NULL, C_TEXT, C_POINT, uilib.COLOR_DARK_GRAY, uilib.NULL]
    uilib.Style frame = [uilib.NULL, C_FRAME, C_POINT, uilib.COLOR_DARK_GRAY, uilib.NULL]

    ; The list is a menu, and what it shows is the view: the games; a
    ; game's page (what to do with it); a game's open rooms; the room the
    ; player is in (what to do there, and its members).
    const ubyte VIEW_GAMES = 0
    const ubyte VIEW_GAME = 1
    const ubyte VIEW_ROOMS = 2
    const ubyte VIEW_ROOM = 3
    ubyte view
    const ubyte TITLE = 25          ; a game's title, with its 0
    const ubyte ROOMS = 6           ; the most rooms it lists
    ubyte[GAMES * vapor.NAME] game_names
    ubyte[GAMES * TITLE] game_titles
    ubyte[GAMES] game_least
    ubyte[GAMES] game_most
    uword[GAMES] game_online
    ubyte[GAMES] game_flags
    ubyte[GAMES] game_files         ; of its build that the server has
    uword[GAMES] game_version       ; of that build

    ; what was downloaded to this disk: the games' names and the versions
    ; of their builds, kept in a file beside them
    const ubyte ENTRY = vapor.NAME + 2
    str indexfile = "vapor.idx"
    str tempfile = "vapor.tmp"
    ubyte[GAMES * ENTRY] index
    bool index_read
    ubyte game_count
    ubyte game_at                   ; the game whose page or rooms are shown
    uword[ROOMS] room_ids
    ubyte[ROOMS * WIDE] room_lines
    ubyte room_count
    ubyte[vapor.MEMBERS * WIDE] member_lines
    uword[vapor.MEMBERS + 4] @nosplit items     ; 12: the games (8) and "update vapor" fit too
    ubyte[vapor.MEMBERS + 4] actions    ; what Return on each of them does
    const ubyte DO_NOTHING = 0
    const ubyte DO_PLAY = 1         ; a quick match
    const ubyte DO_OFFLINE = 2      ; the game, without the network
    const ubyte DO_ROOMS = 3
    const ubyte DO_NEW_ROOM = 4
    const ubyte DO_SCORES = 5
    const ubyte DO_BACK = 6
    const ubyte DO_START = 7        ; in a room: the game
    const ubyte DO_LEAVE = 8
    const ubyte DO_DOWNLOAD = 9     ; the game's files, to this disk
    uilib.ListBox list = [&&items, 1, "Games", 0, 0, 0, 0, 0, 0, false]
    bool in_room

    ; the joystick, which moves in the list as the cursor keys do
    ubyte joy_last
    uword joy_since
    ubyte joy_wait

    const uword LOG_SIZE = 1024
    uilib.TextBuffer log = [memory("log", LOG_SIZE, 1), LOG_SIZE, 0, 0]
    uilib.TextView log_view = [&&log, "Vapor", 0, 0, 0, 0, 0, 0, false]

    str line = "?" * 60
    uilib.InputField line_field = [&&line, len(line) + 1, 0, 0, 0, 0]

    const ubyte FOCUS_LIST = 0
    const ubyte FOCUS_LOG = 1
    const ubyte FOCUS_LINE = 2
    ubyte focus = FOCUS_LIST

    ; What the program keeps on the disk, beside itself: a text file of
    ; lines "name=value", which a player may edit.
    ;   server=host:port    the server (make's SERVER and PORT without it)
    ;   key=40 hex digits   the device's id and secret, as the server gave them
    str conffile = "vapor.conf"     ; a text file: client_platform has the names it is opened by
    str keyfile = "vapor.key"       ; where the key was before there was vapor.conf
    ubyte[20] key
    ubyte[48] server
    uword port
    ubyte[160] conf                 ; the file, as it was read

    bool running = true
    bool net_ready                  ; the network hardware is found
    bool online                     ; logged in
    bool tried_ticket               ; a game's handoff record was looked for
    bool looked_for_key
    bool known                      ; the disk has this device's credentials
    bool keep_old                   ; fetch(): the file that is replaced stays, as vapor.old
    bool updated                    ; this start is the one after an update of itself
    bool waiting                    ; for the next try at a connection
    ubyte wait = 2                  ; seconds until it; 0: only when asked (f1)
    ubyte waited                    ; the seconds of the wait that runs
    uword since
    bool leaving                    ; stop was pressed once
    uword asked
    ubyte[80] message
    ubyte length

    sub screen_on() {
        ; -- the screen as this program has it
        uilib.init()
        client_platform.colors(true)
        txt.lowercase()
        txt.cls()
    }

    sub screen_off() {
        ; -- and as it was, for whatever comes next
        uilib.done()
        client_platform.colors(false)
    }

    sub start() {
        storage()
        screen_on()
        layout()
        vapor.hello_flags = 1
        connect()
        loop()
        client_agent.stop()
        vapor.bye()
        socket.close_all()
        leave()                 ; the drive is left in the root, for the next LOAD"VAPOR"
        screen_off()
        txt.cls()
        ; With stop still down BASIC would say BREAK in the line it was started
        ; from.  On the C64 the key is asked for in the KERNAL's own cell: Prog8
        ; turns the STOP vector off while a program runs, so STOP2 never sees it.
        ; A second RUN would find the variables of the blocks, the libraries'
        ; among them, as this run left them, and go wrong: so the program
        ; takes itself out of BASIC's memory (the link of its one line), and
        ; RUN finds nothing.  It is loaded again.
        client_platform.forget()
        if sys.target == 64 {
            while @($91) == $7f {
            }
            sys.wait(6)
            cbm.kbdbuf_clear()
        } else {
            while cbm.STOP2() {
            }
        }
    }

    sub layout() {
        ubyte w = uilib.screen_width
        ubyte h = uilib.screen_height
        line[0] = 0
        items[0] = "..."
        if w >= 60 {
            ; side by side: the list on the left, the log on the right
            list.col = 0
            list.row = 1
            list.width = max(w / 3, 19)     ; a name, a state, the frame
            list.height = h - 4
            log_view.col = list.width
            log_view.row = 1
            log_view.width = w - list.width
            log_view.height = h - 4
        } else {
            ; a narrow screen: the list above, six of its lines, and the log
            ; below it with the screen's whole width for its texts
            list.col = 0
            list.row = 1
            list.width = w
            list.height = LIST_ROWS
            log_view.col = 0
            log_view.row = 1 + LIST_ROWS
            log_view.width = w
            log_view.height = h - 4 - LIST_ROWS
        }
        bar()
        uilib.fill(0, h - 3, w, uilib.SPACE, C_TYPED, false)
        uilib.put(0, h - 3, uilib.screen_char('>'), C_POINT)
        line_field.col = 2
        line_field.row = h - 3
        line_field.width = w - 3
        line_field.color = C_TYPED
        hint(h - 2, "_return_ choose  _left_ back  _tab_ next")
        hint(h - 1, "_f1_ connect  _stop_ twice: leave vapor")
        void uilib.list_open(&&list, &&frame, false)
        void uilib.textview_open(&&log_view, &&frame, true, false)
        log_tint()
        focus_draw(true)
    }

    sub bar() {
        ; -- the top line: the program, and on the right who the player is
        ;    and whether the server is there (a green or a red square)
        ubyte w = uilib.screen_width
        uilib.fill(0, 0, w, uilib.SPACE, C_FRAME, true)
        uilib.draw_text(1, 0, &version, 12, C_FRAME, true)
        if online {
            ubyte wide = strings.length(&vapor.player)
            if wide + 18 < w
                uilib.draw_text(w - 3 - wide, 0, &vapor.player, wide, C_FRAME, true)
            uilib.put_rev(w - 2, 0, uilib.SPACE, C_ON, true)
        } else {
            if w >= 34
                uilib.draw_text(w - 10, 0, "offline", 7, C_FRAME, true)
            uilib.put_rev(w - 2, 0, uilib.SPACE, C_OFF, true)
        }
    }

    sub hint(ubyte row, ^^ubyte text) {
        ; -- a line of the keys at the bottom: what is between two '_' is a
        ;    key's name, and stands out
        ubyte col = 0
        ubyte color = C_DIM
        ubyte i = 0
        uilib.fill(0, row, uilib.screen_width, uilib.SPACE, C_DIM, false)
        while text[i] != 0 {
            if text[i] == '_' {
                if color == C_DIM
                    color = C_POINT
                else
                    color = C_DIM
            } else {
                uilib.put(col, row, uilib.screen_char(text[i]), color)
                col++
            }
            i++
        }
    }

    sub log_tint() {
        ; -- the log's lines in their colours, after uilib drew them in one.
        ;    A line's first character says what it is: '*' a notice of the
        ;    server's, '<' a line of chat (the name up to '>' stands out),
        ;    '!' something that went wrong, a space a detail of the line
        ;    above it.  Everything else is what the program itself says.
        ubyte inner = log_view.width - 2
        ubyte col = log_view.col + 1
        ubyte row
        for row in log_view.row + 1 to log_view.row + log_view.height - 2 {
            ubyte first = client_platform.cell(col, row)
            ubyte color = C_TEXT
            if first == uilib.screen_char('*')
                color = C_NOTICE
            else if first == uilib.screen_char('!')
                color = C_WRONG
            else if first == uilib.SPACE
                color = C_DIM
            else if first == uilib.screen_char('<') {
                ; the name, as far as its '>'
                ubyte name = 1
                while name < inner and client_platform.cell(col + name, row) != uilib.screen_char('>')
                    name++
                if name < inner {
                    client_platform.ink(col, row, name + 1, C_POINT)
                    client_platform.ink(col + name + 1, row, inner - name - 1, C_TYPED)
                    continue
                }
            }
            client_platform.ink(col, row, inner, color)
        }
    }

    ; ------------------------------------------------------------------
    ; the connection: it is made again whenever it is not there, at first
    ; after 2 seconds and then after twice as long each time, up to a
    ; minute; f1 tries at once.  The program does not end over it.

    sub connect() {
        ; -- try, and say what came of it
        if login() {
            online = true
            bar()
            wait = 2
            in_room = false
            view = VIEW_GAMES
            game_count = 0
            if vapor.update == vapor.UPDATE_NEEDED {
                ; the server serves this one its newer self and nothing else
                if updated {
                    say("the server wants a newer vapor still:")
                    say("that is its keeper's to put right")
                } else {
                    say("this vapor is too old for the server")
                    self_update()
                }
                return
            }
            if vapor.update == vapor.UPDATE_THERE
                say("there is a newer vapor: see the list")
            vapor_lobby.games(0, GAMES)
            if vapor.state >= vapor.ROOM
                enter_room()
        } else {
            vapor.close()
            offline()
        }
    }

    sub offline() {
        ; -- no connection: when to try again
        online = false
        in_room = false
        view = VIEW_GAMES
        game_count = 0
        items[0] = "(not connected)"
        list.title = "Vapor"
        list.count = 1
        list.selected = 0
        list.top = 0
        void uilib.list_open(&&list, &&frame, false)
        uilib.list_draw(&&list, &&style, focus == FOCUS_LIST)
        bar()
        waiting = wait != 0
        since = vapor_platform.ticks()
        if waiting {
            waited = wait
            begin("again in ")
            number(wait)
            add(" seconds (f1: now)")
            end()
            wait = min(wait * 2, 60)
        } else {
            say("f1 to connect")
        }
    }

    sub login() -> bool {
        ; -- with a game's ticket (once, at the start), or as the player
        ;    this device is, or as a new guest
        if not net_ready {
            net_ready = vapor.init()
            if not net_ready {
                say("no network hardware")
                return false
            }
        }
        client_agent.start(true)     ; a test build's; nothing in an ordinary one
        if not tried_ticket {
            tried_ticket = true
            ; started by the one before it, which had just downloaded it?
            ^^ubyte mark = vapor_platform.handoff()
            if mark[0] == $56 and mark[1] == $55 and mark[2] == $50 and mark[3] == $44 {
                mark[0] = 0
                updated = true
                say("this is the new vapor")
            }
            if vapor_lobby.back(version) {
                say2("connected: back as ", &vapor.player)
                return true
            }
            if vapor.status != vapor.NO_TICKET and vapor.status != vapor.EXPIRED {
                status("no connection")
                return false
            }
        }
        conf_load()
        say2("connecting to ", &server)
        if not vapor.open(&server, port, "", version) {
            status("no connection")
            return false
        }
        ; as the player this device is, if the disk has its credentials
        if known {
            if vapor.login_device(&key) {
                say2("connected: you are ", &vapor.player)
                return true
            }
            if vapor.status != vapor.EXPIRED {
                status("the login failed")
                return false
            }
            say("the server does not know this device")
        }
        if not vapor.login_guest() {
            if vapor.status == 7
                say("too many new players from here: later")
            else
                status("the login failed")
            return false
        }
        say2("connected: you are ", &vapor.player)
        ubyte i
        for i in 0 to len(key) - 1
            key[i] = vapor.credentials[i]
        known = true
        conf_save()
        return true
    }

    ; ------------------------------------------------------------------
    ; vapor.conf

    sub conf_load() {
        ; -- once: the server and the key from vapor.conf.  Without the
        ;    file: the server this program was built for, and the key of
        ;    a vapor.key from before, which then goes into a vapor.conf.
        if looked_for_key
            return
        looked_for_key = true
        copy(&server, cfg.server, len(server) - 1)
        port = cfg.port
        known = false
        diskio.drivenumber = restart_platform.device()
        if diskio.f_open(client_platform.conf_read) {
            uword count = diskio.f_read(&conf, len(conf) - 1)
            diskio.f_close()
            conf[count] = 0
            ubyte at = 0
            while conf[at] != 0 {
                if conf_is(at, "server=")
                    conf_server(at + 7)
                else if conf_is(at, "key=")
                    known = conf_key(at + 4)
                ; to the next line: after a return, a line feed, or both
                while conf[at] != 0 and conf[at] != 13 and conf[at] != 10
                    at++
                while conf[at] == 13 or conf[at] == 10
                    at++
            }
            return
        }
        if read_file(keyfile, &key, len(key)) {
            known = true
            if conf_save()
                diskio.delete(keyfile)
        }
    }

    sub conf_is(ubyte at, ^^ubyte name) -> bool {
        ; -- does the line at this place begin with the name?  Letters
        ;    count as the same in either case, and in PETSCII or ASCII.
        ubyte i = 0
        while name[i] != 0 {
            if conf[at + i] & $5f != name[i] & $5f
                return false
            i++
        }
        return true
    }

    sub conf_server(ubyte at) {
        ; -- "host" or "host:port"
        ubyte i = 0
        while conf[at] > ' ' and conf[at] != ':' and i < len(server) - 1 {
            ; a letter as this machine's texts have it, whether the file
            ; was typed here or comes from a machine with ASCII
            ubyte ch = conf[at]
            if ch >= $61 and ch <= $7a
                ch -= $20
            else if ch >= $c1 and ch <= $da
                ch -= $80
            server[i] = ch
            i++
            at++
        }
        if i == 0
            return              ; none: the one it was built for
        server[i] = 0
        if conf[at] == ':' {
            uword value = 0
            at++
            while conf[at] >= '0' and conf[at] <= '9' {
                value = value * 10 + (conf[at] - '0')
                at++
            }
            if value != 0
                port = value
        }
    }

    sub conf_key(ubyte at) -> bool {
        ; -- 40 hex digits; false for anything else
        ubyte i
        for i in 0 to len(key) - 1 {
            ubyte high = conf_digit(conf[at])
            ubyte low = conf_digit(conf[at + 1])
            if high > 15 or low > 15
                return false
            key[i] = (high << 4) | low
            at += 2
        }
        return true
    }

    sub conf_digit(ubyte ch) -> ubyte {
        ; -- a hex digit's value; 255 for what is none
        if ch >= '0' and ch <= '9'
            return ch - '0'
        ch &= $5f               ; a letter, whatever its case and character set
        if ch >= $41 and ch <= $46
            return ch - $41 + 10
        return 255
    }

    sub conf_save() -> bool {
        ; -- the file again, with what is known now
        str digits = "0123456789abcdef"
        diskio.drivenumber = restart_platform.device()
        diskio.delete(conffile)
        bool good = diskio.f_open_w(client_platform.conf_write)
        if good {
            begin("server=")
            add(&server)
            add(":")
            number(port)
            good = conf_line()
            if good and known {
                begin("key=")
                ubyte i
                for i in 0 to len(key) - 1 {
                    message[length] = digits[key[i] >> 4]
                    message[length + 1] = digits[key[i] & 15]
                    length += 2
                }
                good = conf_line()
            }
            diskio.f_close_w()
        }
        if not good
            say("! the disk did not take vapor.conf")
        return good
    }

    sub conf_line() -> bool {
        ; -- what begin() and add() made, as a line of the file
        message[length] = 13
        return diskio.f_write(&message, length + 1)
    }

    sub loop() {
        while running {
            ubyte key = uilib.pollkey()
            if key == 0 and focus == FOCUS_LIST
                key = joy_key()
            if key == 0 {
                if online
                    network()
                else if waiting and vapor_platform.ticks() - since >= (waited as uword) * 60
                    connect()
                continue
            }
            if key == uilib.KEY_LEFT and focus == FOCUS_LIST {
                ; before the list has it: a step back in the menus
                back()
                continue
            }
            ubyte step = uilib.STEP_UNUSED
            when focus {
                FOCUS_LIST -> step = uilib.list_step(&&list, &&style, key)
                FOCUS_LOG -> {
                    step = uilib.textview_step(&&log_view, &&style, key)
                    log_tint()
                }
                FOCUS_LINE -> step = uilib.input_step(&&line_field, key)
            }
            when step {
                uilib.STEP_DONE -> {
                    if focus == FOCUS_LIST
                        chosen()
                    else if focus == FOCUS_LINE and line[0] != 0 {
                        typed()
                        line[0] = 0
                        focus_draw(true)
                    }
                }
                uilib.STEP_CANCEL -> {
                    if focus == FOCUS_LINE
                        focus_draw(true)
                    else if focus == FOCUS_LIST and (view == VIEW_GAME or view == VIEW_ROOMS)
                        back()
                    else if leaving and vapor_platform.ticks() - asked < 240
                        running = false
                    else {
                        ; twice: it does not end by one key
                        leaving = true
                        asked = vapor_platform.ticks()
                        say("stop again to leave vapor")
                    }
                }
                uilib.STEP_UNUSED -> {
                    when key {
                        uilib.KEY_TAB -> {
                            focus_draw(false)
                            focus++
                            if focus > FOCUS_LINE
                                focus = FOCUS_LIST
                            focus_draw(true)
                        }
                        uilib.KEY_F1 -> {
                            if online
                                say("connected")
                            else
                                connect()
                        }
                        uilib.KEY_F5 -> {
                            if in_room
                                play()
                            else if online
                                say("choose a game first")
                            else
                                say("not connected (f1)")
                        }
                        uilib.KEY_F7 -> {
                            if in_room
                                vapor.leave()
                        }
                    }
                }
            }
        }
    }

    sub focus_draw(bool focused) {
        when focus {
            FOCUS_LIST -> uilib.list_draw(&&list, &&style, focused)
            FOCUS_LINE -> {
                if focused {
                    uilib.input_start(&&line_field)
                    uilib.input_draw(&&line_field, uilib.input_cursor, false)
                } else
                    uilib.input_draw(&&line_field, 255, false)
            }
        }
    }

    ; ------------------------------------------------------------------
    ; what the player does

    sub joy_key() -> ubyte {
        ; -- the joystick as a key: up and down, left for back, right or
        ;    fire to choose.  A direction that is held comes again, after a
        ;    moment and then faster; fire does not.
        ubyte now = client_platform.joystick()
        if now == 0 {
            joy_last = 0
            return 0
        }
        uword clock = vapor_platform.ticks()
        if now == joy_last {
            if now & 16 != 0 or clock - joy_since < joy_wait
                return 0
            joy_wait = 8
        } else {
            joy_last = now
            joy_wait = 24
        }
        joy_since = clock
        if now & 16 != 0
            return uilib.KEY_ENTER
        if now & 1 != 0
            return uilib.KEY_UP
        if now & 2 != 0
            return uilib.KEY_DOWN
        if now & 4 != 0
            return uilib.KEY_LEFT
        return uilib.KEY_ENTER
    }

    sub chosen() {
        ; -- Return on the list
        if not online {
            say("not connected (f1)")
            return
        }
        ^^ubyte name = &game_names + (game_at as uword) * vapor.NAME
        if view == VIEW_ROOM
            name = &vapor.room_game
        when view {
            VIEW_GAMES -> {
                if list.selected < game_count
                    show_game(list.selected)
                else if vapor.update != vapor.UPDATE_NONE and list.selected == list.count - 1
                    self_update()
            }
            VIEW_GAME, VIEW_ROOM -> {
                when actions[list.selected] {
                    DO_PLAY -> {
                        say2("a room of ", name)
                        vapor_lobby.quick(name)
                    }
                    DO_OFFLINE -> offline_game(name)
                    DO_DOWNLOAD -> download(game_at)
                    DO_ROOMS -> {
                        room_count = 0
                        vapor_lobby.rooms(0, ROOMS, name)
                    }
                    DO_NEW_ROOM -> vapor_lobby.create(2, 0, name, "")
                    DO_SCORES -> {
                        say3("the best at ", name, ":")
                        vapor_lobby.scores(0, 8, false, name)
                    }
                    DO_BACK -> show_games()
                    DO_START -> play()
                    DO_LEAVE -> vapor.leave()
                }
            }
            VIEW_ROOMS -> {
                if list.selected < room_count
                    vapor_lobby.join(room_ids[list.selected], "")
                else
                    show_game(game_at)
            }
        }
    }

    sub back() {
        ; -- a step back in the menus: left, or stop
        when view {
            VIEW_GAME -> show_games()
            VIEW_ROOMS -> show_game(game_at)
        }
    }

    sub typed() {
        ; -- Return on the line: a command, or chat
        if not online {
            say("not connected (f1)")
            return
        }
        if line[0] == '/' {
            if line[1] == 'n' and line[2] == 'a' and line[3] == 'm' and line[4] == 'e' and line[5] == ' ' {
                vapor_lobby.rename(&line + 6)
                return
            }
            if line[1] == 'p' and line[2] == 'a' and line[3] == 'i' and line[4] == 'r' {
                if in_room
                    say("leave the room first")
                else
                    vapor_lobby.pair()
                return
            }
            say("commands: /name x  /pair")
            return
        }
        if in_room
            vapor_lobby.say(vapor_lobby.ROOM, "", line)
        else
            vapor_lobby.say(vapor_lobby.LOBBY, "", line)
        begin("<")
        add(&vapor.player)
        add("> ")
        add(line)
        end()
    }

    sub room_game_at() -> ubyte {
        ; -- which of the listed games the room's is; 255: not among them
        ubyte i
        if game_count != 0 {
            for i in 0 to game_count - 1 {
                if strings.compare(&game_names + (i as uword) * vapor.NAME, &vapor.room_game) == 0
                    return i
            }
        }
        return 255
    }

    sub missing() -> ubyte {
        ; -- how many players the room's game still needs
        ubyte which = room_game_at()
        ubyte least = 2
        if which != 255
            least = game_least[which]
        ubyte here = 0
        ubyte i
        for i in 0 to vapor.MEMBERS - 1 {
            if vapor.who_state[i] != vapor.M_EMPTY
                here++
        }
        if here >= least
            return 0
        return least - here
    }

    sub on_disk(^^ubyte name) -> bool {
        ; -- is the game's program there?  True: and its directory is the
        ;    current one, for it to be started from
        if enter(name, false) and exists(name)
            return true
        leave()
        say3("the game ", name, " is not on this disk")
        return false
    }

    ; ------------------------------------------------------------------
    ; directories

    sub storage() {
        ; -- at the start: to the root (a game that ended leaves the drive
        ;    in its directory), and does the drive have directories?
        diskio.drivenumber = restart_platform.device()
        root()
        diskio.send_command("md:vpr")
        diskio.send_command(cd_lib)
        dirs = diskio.status_code() == 0
        if not dirs
            home_at = &home + 3     ; the plain name: a 1581's "/" is a partition's (the MEGA65's D81)
        leave()
    }

    sub enter(^^ubyte name, bool make) -> bool {
        ; -- into a game's directory (name 0: into vpr itself), from the
        ;    root, one level with each command: that is what every drive
        ;    takes.  make: the directory is made if it is not there.
        ;    Without directories: nothing, and true.
        ubyte[4 + vapor.NAME] command
        command[0] = 'c'
        command[1] = 'd'
        command[2] = ':'
        diskio.drivenumber = restart_platform.device()
        if not dirs
            return true
        diskio.send_command(cd_lib)
        if name != 0 {
            copy(&command + 3, name, vapor.NAME - 1)
            if make {
                command[0] = 'm'
                diskio.send_command(&command)
                command[0] = 'c'
            }
            diskio.send_command(&command)
        }
        return diskio.status_code() == 0
    }

    sub leave() {
        ; -- back to the root
        if dirs
            root()
    }

    sub root() {
        ; -- both ways of saying it: a drive that does not know one of
        ;    them answers with an error and stays where it is
        diskio.send_command(cd_root)
        diskio.send_command(cd_root2)
    }

    ; ------------------------------------------------------------------
    ; downloads: a game's files from the server to this disk

    sub index_load() {
        if index_read
            return
        index_read = true
        void enter(0, false)
        if not read_file(indexfile, &index, len(index))
            sys.memset(&index, len(index), 0)
        leave()
    }

    sub index_find(^^ubyte name) -> ubyte {
        ; -- the entry of a game; 255: it was not downloaded to this disk
        index_load()
        ubyte i
        for i in 0 to GAMES - 1 {
            if index[i * ENTRY] != 0 and strings.compare(&index + i * ENTRY, name) == 0
                return i
        }
        return 255
    }

    sub index_version(ubyte at) -> uword {
        return mkword(index[at * ENTRY + vapor.NAME + 1], index[at * ENTRY + vapor.NAME])
    }

    sub index_put(^^ubyte name, uword version) {
        ; -- note a game's version, and write the index
        ubyte at = index_find(name)
        ubyte i
        if at == 255 {
            at = 0
            for i in 0 to GAMES - 1 {
                if index[i * ENTRY] == 0 {
                    at = i
                    break
                }
            }
        }
        copy(&index + at * ENTRY, name, vapor.NAME - 1)
        index[at * ENTRY + vapor.NAME] = lsb(version)
        index[at * ENTRY + vapor.NAME + 1] = msb(version)
        void enter(0, false)
        diskio.delete(indexfile)
        if not diskio.save(indexfile, &index, len(index))
            say("the disk did not take vapor.idx")
        leave()
    }

    sub download(ubyte which) {
        ; -- all files of the game's build, then the note of its version
        ^^ubyte name = &game_names + (which as uword) * vapor.NAME
        ubyte part
        if not enter(name, true) {
            leave()
            say("this disk cannot be written to")
            return
        }
        for part in 0 to game_files[which] - 1 {
            if not fetch(name, part) {
                leave()
                if online
                    say("the download failed")
                return
            }
        }
        leave()
        index_put(name, game_version[which])
        say2(name, " is on this disk")
        show_game(which)
    }

    sub self_update() {
        ; -- the newer Vapor Client that the server has, in this one's
        ;    place: its files as a game's, the program that runs kept as
        ;    vapor.old, and the new one is loaded and started.
        if in_room {
            say("leave the room first")
            return
        }
        say("getting the new vapor")
        diskio.drivenumber = restart_platform.device()
        diskio.delete(oldfile)          ; room for the new one
        keep_old = true
        ubyte part
        for part in 0 to vapor.update_files - 1 {
            if not fetch(program, part) {
                keep_old = false
                if online
                    say("the update failed: this vapor stays")
                return
            }
        }
        keep_old = false
        say("starting the new vapor")
        ; a mark for the new one, where a game's ticket would be: "VUPD"
        ^^ubyte mark = vapor_platform.handoff()
        mark[0] = $56
        mark[1] = $55
        mark[2] = $50
        mark[3] = $44
        client_agent.stop()
        screen_off()
        void vapor_lobby.start_offline(program, home_at)
        mark[0] = 0
        failed_start()
    }

    sub fetch(^^ubyte name, ubyte part) -> bool {
        ; -- one file: into a file of another name first, and under its own
        ;    only when all of it came and its CRC is right.  The program
        ;    does nothing else meanwhile.
        ubyte[20] saveas
        long total = 0
        long got = 0
        uword crc = 0
        uword told = 0
        bool head = false
        bool writing = false
        bool good = true
        uword heard = vapor_platform.ticks()
        diskio.drivenumber = restart_platform.device()
        vapor_lobby.file(name, part)
        repeat {
            ubyte kind = vapor.poll()
            if kind == 0 {
                if vapor_platform.ticks() - heard > 60 * 40 {
                    ; nothing for 40 seconds: the connection is no good
                    status("the server went silent")
                    good = false
                    break
                }
                continue
            }
            heard = vapor_platform.ticks()
            when kind {
                vapor_lobby.T_FILE -> {
                    if vapor_lobby.file_head() {
                        head = true
                        total = vapor_lobby.filesize
                        copy(&saveas, vapor_lobby.name, len(saveas) - 1)
                        begin("getting ")
                        add(&saveas)
                        add(", ")
                        number_k(total)
                        add(" kb")
                        end()
                        diskio.delete(tempfile)
                        writing = diskio.f_open_w(tempfile)
                        if not writing {
                            say("this disk cannot be written to")
                            good = false
                        }
                    }
                }
                vapor_lobby.T_BLOCK -> {
                    ; the bytes go on coming when the disk failed: they are read and dropped
                    if writing {
                        ubyte i
                        math.crc16_start(crc)
                        for i in 0 to vapor.size - 1
                            math.crc16_update(vapor.data[i])
                        crc = math.crc16_end(0)
                        if not diskio.f_write(vapor.data, vapor.size) {
                            say("the disk is full, or failed")
                            good = false
                            diskio.f_close_w()
                            writing = false
                        }
                        got += vapor.size
                        if lsw(got >> 10) >= told + 4 {
                            told = lsw(got >> 10)
                            begin(" ")
                            number(told)
                            add(" kb")
                            end()
                        }
                    }
                }
                vapor.T_ANSWER -> {
                    if vapor.answer_to == vapor_lobby.T_FILE {
                        if vapor.status != vapor.OK {
                            status("the server has no such file")
                            good = false
                        }
                        break
                    }
                }
                vapor.T_ERROR -> {
                    status("the connection is gone")
                    good = false
                    wait = 2
                    break
                }
            }
        }
        if writing
            diskio.f_close_w()
        if good and (not head or got != total or crc != vapor_lobby.crc) {
            say("the file did not come whole")
            good = false
        }
        if good {
            if keep_old and part == 0 {
                ; the program that runs: not deleted but kept, under another name
                diskio.rename(&saveas, oldfile)
                if not exists(oldfile)
                    void copy_file(&saveas, oldfile)
            }
            diskio.delete(&saveas)
            diskio.rename(tempfile, &saveas)
            if not exists(&saveas) {
                ; a drive that does not rename (the X16's card behind a
                ; Calypso says SYNTAX ERROR): the bytes are copied over
                good = copy_file(tempfile, &saveas)
                diskio.delete(tempfile)
                if not good
                    say("the disk did not take the file")
            }
        } else {
            diskio.delete(tempfile)
            if vapor.state == vapor.OFF
                offline()
        }
        return good
    }

    sub read_file(^^ubyte name, ^^ubyte target, uword size) -> bool {
        ; -- a file that diskio.save() wrote (an address of two bytes in
        ;    front), of exactly this size, into memory.  Not with
        ;    diskio.load(): on an X16 with a Calypso that wrote over a
        ;    few hundred bytes behind the end of a short file.
        ubyte[2] address
        if not diskio.f_open(name)
            return false
        bool good = diskio.f_read(&address, 2) == 2
        if good
            good = diskio.f_read(target, size) == size
        diskio.f_close()
        return good
    }

    sub exists(^^ubyte name) -> bool {
        if not diskio.f_open(name)
            return false
        diskio.f_close()
        return true
    }

    sub copy_file(^^ubyte source, ^^ubyte target) -> bool {
        ; -- one file's bytes into another, both open at once
        if not diskio.f_open(source)
            return false
        if not diskio.f_open_w(target) {
            diskio.f_close()
            return false
        }
        bool good = true
        repeat {
            uword count = diskio.f_read(&message, len(message))
            if count == 0
                break
            if not diskio.f_write(&message, count) {
                good = false
                break
            }
        }
        diskio.f_close_w()
        diskio.f_close()
        return good
    }

    sub number_k(long bytes) {
        number(lsw((bytes + 1023) >> 10))
    }

    sub offline_game(^^ubyte name) {
        ; -- the game without the network: out of the room and off the
        ;    server, and it is loaded; it comes back here when it ends
        if not on_disk(name)
            return
        say2("loading ", name)
        client_agent.stop()
        screen_off()
        void vapor_lobby.start_offline(name, home_at)
        failed_start()
    }

    sub failed_start() {
        ; -- still here: the game was not loaded, and the connection is closed
        leave()
        screen_on()
        layout()
        status("it could not be started")
        wait = 2
        offline()
    }

    sub play() {
        ; -- to the game: it is the file of the game's name.  Not before
        ;    the room has the players the game needs: the wait is here,
        ;    not in the game.
        if missing() != 0 {
            say("not yet: the game needs another player")
            return
        }
        if not on_disk(&vapor.room_game)
            return
        say2("loading ", &vapor.room_game)
        client_agent.stop()
        screen_off()
        void vapor_lobby.start_game(&vapor.room_game, home_at)
        ; still here: that failed, and the connection is closed
        leave()
        screen_on()
        layout()
        status("the game could not be started")
        wait = 2
        offline()
    }

    ; ------------------------------------------------------------------
    ; what the server says

    sub network() {
        repeat 4 {
            when vapor.poll() {
                0 -> return
                vapor_lobby.T_GAME -> {
                    if game_count < GAMES and vapor_lobby.game() {
                        copy(&game_names + (game_count as uword) * vapor.NAME, vapor_lobby.name, vapor.NAME - 1)
                        copy(&game_titles + (game_count as uword) * TITLE, vapor_lobby.title, TITLE - 1)
                        game_least[game_count] = vapor_lobby.least
                        game_most[game_count] = vapor_lobby.most
                        game_online[game_count] = vapor_lobby.online
                        game_flags[game_count] = vapor_lobby.flags
                        game_files[game_count] = vapor_lobby.files
                        game_version[game_count] = vapor_lobby.version
                        game_count++
                    }
                }
                vapor_lobby.T_ABOUT -> {
                    if vapor_lobby.about_line()
                        say(vapor_lobby.text)
                }
                vapor_lobby.T_ROOM -> {
                    if room_count < ROOMS and vapor_lobby.room() {
                        ; "the room's name 1/2"
                        room_ids[room_count] = vapor_lobby.id
                        begin(vapor_lobby.title)
                        add(" ")
                        number(vapor_lobby.members)
                        add("/")
                        number(vapor_lobby.most)
                        message[min(length, WIDE - 1)] = 0
                        copy(&room_lines + (room_count as uword) * WIDE, &message, WIDE - 1)
                        room_count++
                    }
                }
                vapor_lobby.T_SCORE -> {
                    if vapor_lobby.score() {
                        begin(" ")
                        number(vapor_lobby.rank)
                        add(". ")
                        add(vapor_lobby.name)
                        add("  ")
                        number(lsw(vapor_lobby.points))
                        end()
                    }
                }
                vapor.T_ANSWER -> answered()
                vapor.T_JOINED -> enter_room()
                vapor.T_WHO -> {
                    if in_room {
                        ubyte who = vapor.data[0]
                        if who < vapor.MEMBERS and vapor.who_state[who] == vapor.M_EMPTY
                            say("a member left")
                        show_members(false)
                    }
                }
                vapor.T_MESSAGE -> {
                    if vapor_lobby.message() {
                        if vapor_lobby.channel == vapor_lobby.NOTICE
                            say2("* ", vapor_lobby.text)
                        else
                            {
                            begin("<")
                            add(vapor_lobby.name)
                            add("> ")
                            add(vapor_lobby.text)
                            end()
                        }
                    }
                }
                vapor.T_LOGIN -> {
                    if vapor.login_flags & 1 != 0
                        say2("this device is claimed: you are ", &vapor.player)
                    else
                        say2("you are ", &vapor.player)
                    bar()
                }
                vapor_lobby.T_PAIR -> {
                    if vapor_lobby.pair_code() {
                        say2("pairing code: ", vapor_lobby.text)
                        say("type it at the server's web page")
                    }
                }
                vapor.T_STARTED -> say("the game started")
                vapor.T_ERROR -> {
                    if vapor.status == 13 {
                        ; the account logged in somewhere else: not to fight over it
                        say("this player logged in elsewhere")
                        wait = 0
                    } else {
                        status("the connection is gone")
                        wait = 2
                    }
                    offline()
                    return
                }
            }
        }
    }

    sub answered() {
        if vapor.answer_to == vapor_lobby.T_GAME {
            if not in_room
                show_games()
            else
                show_members(false)     ; what the room's menu has depends on its game
            return
        }
        if vapor.answer_to == vapor_lobby.T_ROOM and vapor.status == vapor.OK {
            if view == VIEW_GAME
                show_rooms()
            return
        }
        if vapor.answer_to == vapor_lobby.T_SCORE {
            if vapor.status != vapor.OK or vapor.value == 0
                say(" nobody yet")
            return
        }
        if vapor.answer_to == vapor_lobby.T_ABOUT
            return
        if vapor.status != vapor.OK {
            if vapor.answer_to == vapor_lobby.T_PAIR
                say("this device is claimed already")
            else
                status("refused")
            return
        }
        if vapor.answer_to == vapor.T_LEAVE {
            in_room = false
            view = VIEW_GAMES
            say("back in the lobby")
            show_games()
        }
    }

    sub enter_room() {
        in_room = true
        view = VIEW_ROOM
        begin("room ")
        number(vapor.room)
        add(" of ")
        add(&vapor.room_game)
        end()
        show_members(true)
    }

    sub show_games() {
        ubyte i
        if game_count == 0 {
            items[0] = "(no games)"
        } else {
            for i in 0 to game_count - 1
                items[i] = &game_names + (i as uword) * vapor.NAME
        }
        view = VIEW_GAMES
        ubyte count = max(game_count, 1)
        if vapor.update != vapor.UPDATE_NONE {
            ; the last of the list: this program's newer self
            items[count] = "update vapor"
            count++
        }
        open_list("Games", count)
    }

    sub open_list(^^ubyte title, ubyte count) {
        list.title = title
        list.count = count
        list.selected = 0
        list.top = 0
        void uilib.list_open(&&list, &&frame, false)
        uilib.list_draw(&&list, &&style, focus == FOCUS_LIST)
    }

    sub show_game(ubyte which) {
        ; -- a game's page: what it is, in the log, and what to do with it
        bool again = view == VIEW_ROOMS
        game_at = which
        view = VIEW_GAME
        ^^ubyte title = &game_titles + (which as uword) * TITLE
        ubyte count = 0
        items[count] = "play"
        actions[count] = DO_PLAY
        count++
        if game_flags[which] & vapor_lobby.G_OFFLINE != 0 {
            items[count] = "play offline"
            actions[count] = DO_OFFLINE
            count++
        }
        if game_files[which] != 0 {
            ; the server has it: offered when this disk did not get it from
            ; there, or got another version
            ubyte at = index_find(&game_names + (which as uword) * vapor.NAME)
            if at == 255 {
                items[count] = "download"
                actions[count] = DO_DOWNLOAD
                count++
            } else if index_version(at) != game_version[which] {
                items[count] = "update"
                actions[count] = DO_DOWNLOAD
                count++
            }
        }
        items[count] = "rooms"
        actions[count] = DO_ROOMS
        count++
        items[count] = "new room"
        actions[count] = DO_NEW_ROOM
        count++
        if game_flags[which] & vapor_lobby.G_SCORES != 0 {
            items[count] = "scores"
            actions[count] = DO_SCORES
            count++
        }
        items[count] = "back"
        actions[count] = DO_BACK
        count++
        open_list(title, count)
        if again
            return
        begin(title)
        add(": ")
        number(game_least[which])
        if game_most[which] != game_least[which] {
            add(" to ")
            number(game_most[which])
        }
        add(" players, ")
        number(game_online[which])
        add(" here now")
        end()
        vapor_lobby.about(min(log_view.width - 2, 78), &game_names + (which as uword) * vapor.NAME)
    }

    sub show_rooms() {
        ; -- the game's open rooms, to join one
        ubyte i
        view = VIEW_ROOMS
        if room_count != 0 {
            for i in 0 to room_count - 1
                items[i] = &room_lines + (i as uword) * WIDE
        } else
            say("no open room: play makes one")
        items[room_count] = "back"
        open_list("Rooms", room_count + 1)
    }

    sub show_members(bool opened) {
        ; -- the room's members as the list: "name state"
        ; what to do there first: the game when enough are in the room (in
        ; Vapor one can wait for them, and talk), the game without the
        ; network where it is one, and the way out
        ubyte count = 0
        ubyte i
        if missing() == 0
            items[count] = "start the game"
        else if missing() == 1
            items[count] = "start (needs a player)"
        else
            items[count] = "start (needs players)"
        actions[count] = DO_START
        count++
        ubyte which = room_game_at()
        if which != 255 and game_flags[which] & vapor_lobby.G_OFFLINE != 0 {
            items[count] = "play offline"
            actions[count] = DO_OFFLINE
            count++
        }
        items[count] = "leave the room"
        actions[count] = DO_LEAVE
        count++
        ubyte first = count
        for i in 0 to vapor.MEMBERS - 1 {
            if vapor.who_state[i] != vapor.M_EMPTY {
                ^^ubyte text = &member_lines + ((count - first) as uword) * WIDE
                copy(text, vapor.member_name(i), vapor.NAME - 1)
                ubyte at = 0
                while text[at] != 0
                    at++
                text[at] = ' '
                when vapor.who_state[i] {
                    ; short: a name of 12 and this fit a screen of 40 columns
                    vapor.M_IN_ROOM -> text[at] = 0
                    vapor.M_READY -> copy(text + at + 1, "ok", 8)
                    vapor.M_LOADING -> copy(text + at + 1, "load", 8)
                    vapor.M_PLAYING -> copy(text + at + 1, "play", 8)
                    vapor.M_GONE -> copy(text + at + 1, "lost", 8)
                }
                items[count] = text
                actions[count] = DO_NOTHING
                count++
            }
        }
        if opened {
            open_list("Room", count)
        } else {
            uilib.list_set_items(&&list, &&style, &&items[0], count, focus == FOCUS_LIST)
        }
    }

    ; ------------------------------------------------------------------
    ; lines of the log: begin(), add() and number(), end()

    sub copy(^^ubyte target, ^^ubyte source, ubyte most) {
        ubyte i = 0
        while i < most and source[i] != 0 {
            target[i] = source[i]
            i++
        }
        target[i] = 0
    }

    sub begin(^^ubyte text) {
        length = 0
        add(text)
    }

    sub add(^^ubyte text) {
        ubyte i = 0
        while text[i] != 0 and length < len(message) - 2 {
            message[length] = text[i]
            length++
            i++
        }
    }

    sub number(uword value) {
        ubyte[6] digits
        ubyte at = 5
        digits[5] = 0
        do {
            at--
            digits[at] = '0' + lsb(value % 10)
            value /= 10
        } until value == 0
        add(&digits + at)
    }

    sub end() {
        ; -- into the log, in pieces as wide as the log shows
        ubyte[82] piece
        ubyte width = min(log_view.width - 2, len(piece) - 2)
        ubyte at = 0
        while at < length {
            ubyte count = min(length - at, width)
            ubyte i
            for i in 0 to count - 1
                piece[i] = message[at + i]
            piece[count] = '\n'
            piece[count + 1] = 0
            uilib.textview_add(&&log_view, &&style, &piece)
            at += count
        }
        log_tint()
    }

    sub say(^^ubyte text) {
        begin(text)
        end()
    }

    sub say2(^^ubyte text1, ^^ubyte text2) {
        begin(text1)
        add(text2)
        end()
    }

    sub say3(^^ubyte text1, ^^ubyte text2, ^^ubyte text3) {
        begin(text1)
        add(text2)
        add(text3)
        end()
    }

    sub status(^^ubyte text) {
        ; -- with vapor's status: something went wrong
        begin("! ")
        add(text)
        add(": status ")
        number(vapor.status)
        end()
    }
}
