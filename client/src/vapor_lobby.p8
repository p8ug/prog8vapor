;
; vapor_lobby: what a lobby client needs on top of vapor (the protocol's
; full profile, docs/PROTOCOL.md): the lists of games and rooms, making
; and joining a room, the player's name, chat, score tables, and the way
; to a game and back.  A game does not need this module.
;
; A request is sent and its answer comes through vapor.poll(), like
; everything else: the entries of a list one by one (T_GAME, T_ROOM,
; T_SCORE), then T_ANSWER with vapor.answer_to the request's type and the
; list's total in vapor.value.  For a record that poll() gave, a routine
; here takes it apart: game(), room(), joined(), message(), score(),
; pair_code().
; What they give is good until the next poll().
;
;     vapor_lobby.games(0, 10)
;     repeat {
;         when vapor.poll() {
;             vapor_lobby.T_GAME -> {
;                 vapor_lobby.game()
;                 txt.print(vapor_lobby.title)
;             }
;             vapor.T_ANSWER -> if vapor.answer_to == vapor_lobby.T_GAME ...  ; the end
;         }
;     }
;
; The way to a game: start_game().  The way back: at its start a lobby
; client calls back(), which logs in with the ticket that the game left.
;
; Set vapor.hello_flags to 1 before the connection for chat.
;

%import vapor

vapor_lobby {
    %option ignore_unused

    ; record types
    const ubyte T_CREATE = $43      ; C
    const ubyte T_GAME   = $47      ; G
    const ubyte T_NAME   = $4e      ; N
    const ubyte T_PAIR   = $50      ; P
    const ubyte T_ROOM   = $52      ; R
    const ubyte T_SCORE  = $54      ; T
    const ubyte T_ABOUT  = $55      ; U
    const ubyte T_FILE   = $46      ; F
    const ubyte T_BLOCK  = $42      ; B

    ; a game's flags
    const ubyte G_FILE = 1          ; the server has its file
    const ubyte G_SCORES = 2
    const ubyte G_LOW = 4           ; low scores are better
    const ubyte G_OFFLINE = 8       ; a game without the network too

    ; flags of a room
    const ubyte PRIVATE   = 1
    const ubyte AUTOSTART = 2       ; starts when everyone is ready
    const ubyte IN_GAME   = 2       ; in a list: a game is being played

    ; flags of a game
    const ubyte HAS_FILE   = 1      ; can be downloaded
    const ubyte HAS_SCORES = 2
    const ubyte LOW_SCORES = 4      ; low scores are better

    ; chat channels
    const ubyte LOBBY  = 0
    const ubyte ROOM   = 1
    const ubyte PLAYER = 2
    const ubyte NOTICE = 3          ; from the server

    ; ---- what game(), room(), joined(), message() and score() give ----
    ubyte flags
    ubyte least                     ; a game's players
    ubyte most                      ; a game's or a room's
    ubyte link                      ; the link class a game needs
    uword record                    ; the largest record it needs
    long filesize
    ubyte files                     ; of a game's build here to download
    uword version                   ; of that build: another when a file changed
    uword crc                       ; of a file that comes
    uword online                    ; players of a game now
    uword id                        ; a room's
    ubyte members                   ; in a room of a list
    ubyte channel
    uword rank
    uword seconds                   ; a pairing code lasts
    long points
    ^^ubyte name                    ; a game's, a player's
    ^^ubyte title                   ; a game's title, a room's name
    ^^ubyte text                    ; a chat line, a room's code, a pairing code

    sub after(^^ubyte string) -> ^^ubyte {
        ; -- what follows a string of the payload; stops at the payload's end
        ^^ubyte end = vapor.data + vapor.size
        while string < end and string[0] != 0
            string += 1
        if string < end
            string += 1
        return string
    }

    ; ---- lists ----

    sub games(uword first, ubyte count) {
        ; -- the games for this machine: T_GAME records, then the answer
        vapor.begin(T_GAME)
        vapor.putw(first)
        vapor.put(count)
        void vapor.end()
    }

    sub game() -> bool {
        ; -- take a T_GAME record apart: flags, least, most, link, record,
        ;    filesize, online, name, title
        if vapor.size < 14
            return false
        ^^ubyte d = vapor.data
        flags = d[0]
        least = d[1]
        most = d[2]
        link = d[3]
        record = mkword(d[5], d[4])
        filesize = mklong(d[9], d[8], d[7], d[6])
        online = mkword(d[11], d[10])
        name = d + 12
        title = after(name)
        ; the number of files and the build's version, from a server that says them
        ^^ubyte more = after(title)
        files = 0
        version = 0
        if more + 3 <= vapor.data + vapor.size {
            files = more[0]
            version = mkword(more[2], more[1])
        } else if flags & G_FILE != 0
            files = 1
        return true
    }

    sub rooms(uword first, ubyte count, str ofgame) {
        ; -- the open rooms of a game ("": of the hello's game, or of all)
        vapor.begin(T_ROOM)
        vapor.putw(first)
        vapor.put(count)
        vapor.puts(ofgame)
        void vapor.end()
    }

    sub room() -> bool {
        ; -- take a T_ROOM record apart: id, flags, members, most, name
        ;    (the game's), title (the room's)
        if vapor.size < 7
            return false
        ^^ubyte d = vapor.data
        id = mkword(d[1], d[0])
        flags = d[2]
        members = d[3]
        most = d[4]
        name = d + 5
        title = after(name)
        return true
    }

    sub scores(uword first, ubyte count, bool around, str ofgame) {
        ; -- a game's score table from the top, or around this player
        vapor.begin(T_SCORE)
        vapor.putw(first)
        vapor.put(count)
        vapor.put(around as ubyte)
        vapor.puts(ofgame)
        void vapor.end()
    }

    sub file(str ofgame, ubyte number) {
        ; -- download a file of the game's build for this machine and
        ;    interface (0: the program): a T_FILE record, T_BLOCK records
        ;    with its bytes, then the answer
        vapor.begin(T_FILE)
        vapor.putl(0)
        vapor.puts(ofgame)
        vapor.put(number)
        void vapor.end()
    }

    sub file_head() -> bool {
        ; -- of a T_FILE record: filesize, crc (CRC-16/XMODEM of the whole
        ;    file), name (to save it under)
        if vapor.size < 7
            return false
        ^^ubyte d = vapor.data
        filesize = mklong(d[3], d[2], d[1], d[0])
        crc = mkword(d[5], d[4])
        name = d + 6
        return true
    }

    sub about(ubyte width, str ofgame) {
        ; -- what a game is: T_ABOUT records, a line of text each, no
        ;    longer than width, then the answer with their number
        vapor.begin(T_ABOUT)
        vapor.put(width)
        vapor.puts(ofgame)
        void vapor.end()
    }

    sub about_line() -> bool {
        ; -- of a T_ABOUT record: text
        if vapor.size < 1
            return false
        text = vapor.data
        return true
    }

    sub score() -> bool {
        ; -- take a T_SCORE record apart: rank, points, name
        if vapor.size < 7
            return false
        ^^ubyte d = vapor.data
        rank = mkword(d[1], d[0])
        points = mklong(d[5], d[4], d[3], d[2])
        name = d + 6
        return true
    }

    ; ---- rooms ----

    sub create(ubyte roomflags, ubyte players, str ofgame, str roomname) {
        ; -- make a room and join it: T_JOINED and the members, then the
        ;    answer.  players 0: the game's own; roomname "": the player's
        vapor.begin(T_CREATE)
        vapor.put(roomflags)
        vapor.put(players)
        vapor.puts(ofgame)
        vapor.puts(roomname)
        void vapor.end()
    }

    sub join(uword roomid, str code) {
        ; -- join a room by its id (code ""), or a private one by its code (id 0)
        vapor.begin(vapor.T_JOINED)
        vapor.putw(roomid)
        vapor.puts(code)
        void vapor.end()
    }

    sub quick(str ofgame) {
        ; -- any open room of the game, or a new one (vapor.quick() waits
        ;    for the answer; this does not)
        vapor.begin(vapor.T_QUICK)
        vapor.puts(ofgame)
        void vapor.end()
    }

    sub joined() -> bool {
        ; -- of a T_JOINED record: name (the game's), title (the room's),
        ;    text (a private room's code).  The numbers are in vapor.
        if vapor.size < 8
            return false
        name = vapor.data + 5
        title = after(name)
        text = after(title)
        return true
    }

    sub start() {
        ; -- the host: start the game (everyone ready, enough players)
        vapor.begin(vapor.T_STARTED)
        void vapor.end()
    }

    ; ---- the player ----

    sub rename(str newname) {
        ; -- choose the player's name: T_LOGIN with it, then the answer
        ;    (status 4: taken; 5: not a name)
        vapor.begin(T_NAME)
        vapor.puts(newname)
        void vapor.end()
    }

    sub pair() {
        ; -- ask for a pairing code, to claim this device on the server's
        ;    web page: T_PAIR, then the answer (status 1: claimed already).
        ;    When the player has typed it there, a T_LOGIN comes with the
        ;    account's name and vapor.login_flags 1.
        vapor.begin(T_PAIR)
        void vapor.end()
    }

    sub pair_code() -> bool {
        ; -- take a T_PAIR record apart: seconds, text (the code)
        if vapor.size < 3
            return false
        seconds = mkword(vapor.data[1], vapor.data[0])
        text = vapor.data + 2
        return true
    }

    sub say(ubyte where, str player, str line) {
        ; -- a chat line to LOBBY, ROOM, or PLAYER (then player: the name)
        vapor.begin(vapor.T_MESSAGE)
        vapor.put(where)
        if where == PLAYER
            vapor.puts(player)
        vapor.puts(line)
        void vapor.end()
    }

    sub message() -> bool {
        ; -- take a T_MESSAGE record apart: channel, name (who), text
        if vapor.size < 3
            return false
        channel = vapor.data[0]
        name = vapor.data + 1
        text = after(name)
        return true
    }

    ; ---- to a game and back ----

    sub start_offline(str program, str launcher) -> bool {
        ; -- load a game without a place in a room, to be played without
        ;    the network: out of the room and off the server, no handoff
        ;    record, a restart record that names this program (launcher).
        ;    Comes back, with false, only when that failed.
        vapor.bye()
        vapor.clear_handoff()
        socket.close_all()
        vapor.status = 0
        if restart.install(launcher, restart_platform.device())
            void restart.launch(program)
        return false
    }

    sub start_game(str program, str launcher) -> bool {
        ; -- hand the place in the room over to the game and load it:
        ;    a ticket into the handoff record, bye, a restart record that
        ;    names this program (launcher), and program is loaded and run.
        ;    Comes back, with false, only when something failed:
        ;    vapor.status, or 0 when the restart record could not be made.
        vapor.begin(vapor.T_KEY)
        if not vapor.end()
            return false
        vapor.have_ticket = false
        if not vapor.wait_answer(vapor.T_KEY) or not vapor.have_ticket
            return false
        vapor.write_handoff()
        vapor.begin(vapor.T_BYE)
        void vapor.end()
        vapor.close()
        socket.close_all()
        vapor.status = 0
        if restart.install(launcher, restart_platform.device())
            void restart.launch(program)
        return false
    }

    sub back(str client) -> bool {
        ; -- at a lobby client's start: if a game left a handoff record,
        ;    connect and log in with its ticket.  True: logged in, and in
        ;    the room again if the game kept the place (vapor.state).
        ;    False with vapor.status NO_TICKET: started by hand.
        return vapor.join("", client)
    }
}
