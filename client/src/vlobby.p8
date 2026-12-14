;
; vlobby: the Vapor Client, the program a player loads as "vapor": the
; lobby, on vapor_lobby and uilib.  The games on
; the left (on a screen of 40 columns: above, and the log below); with Return on one, a quick match in a room of it, and the
; list is the room's members (ok: ready; load: its game is loading; play;
; lost).  The log on the right, and under them the
; line to type in: chat, or a command.
;
;   tab     the next of list, log and line
;   f5      in a room: load the game (the file of the game's name) and
;           hand the place over to it; the game comes back here
;   f7      leave the room
;   stop    on the list or the log, twice: leave vapor
;   f1      connect now (it tries by itself, after 2 seconds and then
;           after twice as long each time, up to a minute)
;   /name x     choose the name x
;   /pair       a pairing code, to claim this device on the web page
;
; At its first start it is a guest, and it keeps the device's credentials
; in the file "vapor.key" on the disk it was loaded from: from then on it
; is that player.  /pair shows a code for the server's web page, where the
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
%import uilib
%import vapor_lobby
%import client_config
%import client_agent

main {
    const ubyte GAMES = 8           ; the most it lists
    const ubyte WIDE = 26           ; a line of the list, with its 0
    const ubyte LIST_ROWS = 8       ; the list's height on a narrow screen, with its frame
    str version = "vapor 0.1"

    uilib.Style style = [uilib.NULL, uilib.COLOR_LIGHT_GRAY, uilib.COLOR_RED, uilib.COLOR_DARK_GRAY, uilib.NULL]

    ; the list: the games, or the members of the room
    ubyte[GAMES * vapor.NAME] game_names
    ubyte game_count
    ubyte[vapor.MEMBERS * WIDE] member_lines
    uword[8] @nosplit items
    uilib.ListBox list = [&&items, 1, "Games", 0, 0, 0, 0, 0, 0, false]
    bool in_room

    const uword LOG_SIZE = 1024
    uilib.TextBuffer log = [memory("log", LOG_SIZE, 1), LOG_SIZE, 0, 0]
    uilib.TextView log_view = [&&log, "Vapor", 0, 0, 0, 0, 0, 0, false]

    str line = "?" * 60
    uilib.InputField line_field = [&&line, len(line) + 1, 0, 0, 0, 0]

    const ubyte FOCUS_LIST = 0
    const ubyte FOCUS_LOG = 1
    const ubyte FOCUS_LINE = 2
    ubyte focus = FOCUS_LIST

    ; the device's id and secret, as the server gave them
    str keyfile = "vapor.key"
    ubyte[20] key

    bool running = true
    bool net_ready                  ; the network hardware is found
    bool online                     ; logged in
    bool tried_ticket               ; a game's handoff record was looked for
    bool looked_for_key
    bool known                      ; the disk has this device's credentials
    bool waiting                    ; for the next try at a connection
    ubyte wait = 2                  ; seconds until it; 0: only when asked (f1)
    ubyte waited                    ; the seconds of the wait that runs
    uword since
    bool leaving                    ; stop was pressed once
    uword asked
    ubyte[80] message
    ubyte length

    sub start() {
        uilib.init()
        txt.lowercase()
        txt.cls()
        layout()
        vapor.hello_flags = 1
        connect()
        loop()
        client_agent.stop()
        vapor.bye()
        socket.close_all()
        uilib.done()
        txt.cls()
        ; With stop still down BASIC would say BREAK in the line it was started
        ; from.  On the C64 the key is asked for in the KERNAL's own cell: Prog8
        ; turns the STOP vector off while a program runs, so STOP2 never sees it.
        ; A second RUN would find the variables of the blocks, the libraries'
        ; among them, as this run left them, and go wrong: so the program
        ; takes itself out of BASIC's memory (the link of its one line), and
        ; RUN finds nothing.  It is loaded again.
        @($0801) = 0
        @($0802) = 0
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
            list.row = 0
            list.width = max(w / 3, 19)     ; a name, a state, the frame
            list.height = h - 3
            log_view.col = list.width
            log_view.row = 0
            log_view.width = w - list.width
            log_view.height = h - 3
        } else {
            ; a narrow screen: the list above, six of its lines, and the log
            ; below it with the screen's whole width for its texts
            list.col = 0
            list.row = 0
            list.width = w
            list.height = LIST_ROWS
            log_view.col = 0
            log_view.row = LIST_ROWS
            log_view.width = w
            log_view.height = h - 3 - LIST_ROWS
        }
        uilib.fill(0, h - 3, w, uilib.SPACE, style.color, false)
        uilib.put(0, h - 3, uilib.screen_char('>'), style.color)
        line_field.col = 2
        line_field.row = h - 3
        line_field.width = w - 3
        line_field.color = style.color
        uilib.fill(0, h - 2, w, uilib.SPACE, style.color, false)
        uilib.draw_text(0, h - 2, "tab: next  return: join, say", w, style.color, false)
        uilib.fill(0, h - 1, w, uilib.SPACE, style.color, false)
        uilib.draw_text(0, h - 1, "f1: connect  f5: play  f7: leave", w, style.color, false)
        void uilib.list_open(&&list, &&style, false)
        void uilib.textview_open(&&log_view, &&style, true, false)
        focus_draw(true)
    }

    ; ------------------------------------------------------------------
    ; the connection: it is made again whenever it is not there, at first
    ; after 2 seconds and then after twice as long each time, up to a
    ; minute; f1 tries at once.  The program does not end over it.

    sub connect() {
        ; -- try, and say what came of it
        if login() {
            online = true
            wait = 2
            in_room = false
            game_count = 0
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
        items[0] = "(not connected)"
        list.title = "Vapor"
        list.count = 1
        list.selected = 0
        list.top = 0
        void uilib.list_open(&&list, &&style, false)
        uilib.list_draw(&&list, &&style, focus == FOCUS_LIST)
        waiting = wait != 0
        since = cbm.RDTIM16()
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
            if vapor_lobby.back(version) {
                say2("connected: back as ", &vapor.player)
                return true
            }
            if vapor.status != vapor.NO_TICKET and vapor.status != vapor.EXPIRED {
                status("no connection")
                return false
            }
        }
        say2("connecting to ", cfg.server)
        if not vapor.open(cfg.server, cfg.port, "", version) {
            status("no connection")
            return false
        }
        ; as the player this device is, if the disk has its credentials
        if not looked_for_key {
            looked_for_key = true
            diskio.drivenumber = restart_platform.device()
            known = diskio.load(keyfile, &key) == &key + len(key)
        }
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
        if known
            diskio.delete(keyfile)
        known = true
        if not diskio.save(keyfile, &key, len(key))
            say("the disk did not take vapor.key")
        return true
    }

    sub loop() {
        while running {
            ubyte key = uilib.pollkey()
            if key == 0 {
                if online
                    network()
                else if waiting and cbm.RDTIM16() - since >= (waited as uword) * 60
                    connect()
                continue
            }
            ubyte step = uilib.STEP_UNUSED
            when focus {
                FOCUS_LIST -> step = uilib.list_step(&&list, &&style, key)
                FOCUS_LOG -> step = uilib.textview_step(&&log_view, &&style, key)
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
                    else if leaving and cbm.RDTIM16() - asked < 240
                        running = false
                    else {
                        ; twice: it does not end by one key
                        leaving = true
                        asked = cbm.RDTIM16()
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

    sub chosen() {
        ; -- Return on the list
        if not online {
            say("not connected (f1)")
            return
        }
        if in_room or game_count == 0
            return
        say2("a room of ", items[list.selected])
        vapor_lobby.quick(items[list.selected])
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
        say2("me: ", line)
    }

    sub play() {
        ; -- to the game: it is the file of the game's name
        diskio.drivenumber = restart_platform.device()
        if not diskio.f_open(&vapor.room_game) {
            say3("the game ", &vapor.room_game, " is not on this disk")
            return
        }
        diskio.f_close()
        say2("loading ", &vapor.room_game)
        client_agent.stop()
        uilib.done()
        void vapor_lobby.start_game(&vapor.room_game, "vapor")
        ; still here: that failed, and the connection is closed
        uilib.init()
        txt.lowercase()
        txt.cls()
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
                        game_count++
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
                            say3(vapor_lobby.name, ": ", vapor_lobby.text)
                    }
                }
                vapor.T_LOGIN -> {
                    if vapor.login_flags & 1 != 0
                        say2("this device is claimed: you are ", &vapor.player)
                    else
                        say2("you are ", &vapor.player)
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
            return
        }
        if vapor.status != vapor.OK {
            if vapor.answer_to == vapor_lobby.T_PAIR
                say("this device is claimed already")
            else
                status("refused")
            return
        }
        if vapor.answer_to == vapor.T_LEAVE {
            in_room = false
            say("back in the lobby")
            show_games()
        }
    }

    sub enter_room() {
        in_room = true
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
        list.title = "Games"
        list.count = max(game_count, 1)
        list.selected = 0
        list.top = 0
        void uilib.list_open(&&list, &&style, false)
        uilib.list_draw(&&list, &&style, focus == FOCUS_LIST)
    }

    sub show_members(bool opened) {
        ; -- the room's members as the list: "name state"
        ubyte count = 0
        ubyte i
        for i in 0 to vapor.MEMBERS - 1 {
            if vapor.who_state[i] != vapor.M_EMPTY {
                ^^ubyte text = &member_lines + (count as uword) * WIDE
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
                count++
            }
        }
        if count == 0 {
            items[0] = "(nobody yet)"
            count = 1
        }
        if opened {
            list.title = "Room"
            list.count = count
            list.selected = 0
            list.top = 0
            void uilib.list_open(&&list, &&style, false)
            uilib.list_draw(&&list, &&style, focus == FOCUS_LIST)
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
        ; -- with vapor's status
        begin(text)
        add(": status ")
        number(vapor.status)
        end()
    }
}
