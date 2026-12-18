;
; vapor: the core client of the Vapor protocol (docs/PROTOCOL.md), for a
; game.  One TCP connection to vapord, made with the socket library.
;
; A game that was started by a lobby client:
;
;     if not vapor.init() ...                       ; the network (socket.init)
;     defer socket.close_all()
;     if vapor.join("mygame", "mygame 1.0") {       ; the handoff record's ticket
;         vapor.ready(true)
;         repeat {
;             when vapor.poll() {
;                 vapor.T_STARTED -> ...            ; vapor.seed, vapor.turn
;                 vapor.T_DATA -> ...               ; vapor.from, vapor.data, vapor.size
;                 vapor.T_ERROR -> ...              ; the connection is gone: vapor.status
;             }
;             ...
;             vapor.send(vapor.TO_OTHERS, &move, 3)
;         }
;     }
;     vapor.exit()                                  ; back to the lobby client, if it left a way
;
; A game without one (vapor.status is NO_TICKET after join()) can go by
; itself: open(), login_guest() or login_device(), quick().
;
; poll() never waits.  It must be called every few seconds at least, in a
; game too: the server closes a connection that does not answer it.  poll()
; in turn asks the server for a sign of life when nothing came for 20
; seconds, and gives the connection up after 35 (T_ERROR, TIMED_OUT);
; reconnect() is the way back.
; The payload that poll() gives (vapor.data) is good until the next poll().
;
; Text (the game's name, players' names) is in the character set of
; vapor.charset on both sides; the server converts.
;
; The target's vapor_platform.p8 has the machine's number, the place of
; the handoff record and the clock.
;

%import socket_platform
%import restart
%import vapor_platform
%import vapor_interface

vapor {
    %option ignore_unused

    const uword PORT = 8665
    const ubyte VERSION = 1

    ; record types (ASCII, whatever the program's character set is)
    const ubyte T_ANSWER  = $41     ; A
    const ubyte T_DATA    = $44     ; D
    const ubyte T_ERROR   = $45     ; E
    const ubyte T_HELLO   = $48     ; H
    const ubyte T_IDLE    = $49     ; I
    const ubyte T_JOINED  = $4a     ; J
    const ubyte T_KEY     = $4b     ; K
    const ubyte T_LOGIN   = $4c     ; L
    const ubyte T_MESSAGE = $4d     ; M
    const ubyte T_OUTCOME = $4f     ; O
    const ubyte T_QUICK   = $51     ; Q
    const ubyte T_STARTED = $53     ; S
    const ubyte T_SERVICE = $56     ; V
    const ubyte T_WHO     = $57     ; W
    const ubyte T_LEAVE   = $58     ; X
    const ubyte T_READY   = $59     ; Y
    const ubyte T_BYE     = $5a     ; Z

    ; vapor.state
    const ubyte OFF       = 0       ; no connection
    const ubyte CONNECTED = 1
    const ubyte GREETED   = 2       ; the hello is answered
    const ubyte LOBBY     = 3       ; logged in
    const ubyte ROOM      = 4
    const ubyte PLAYING   = 5

    ; vapor.status: the server's (docs/PROTOCOL.md, Status), and our own
    const ubyte OK        = 0
    const ubyte EXPIRED   = 9       ; a ticket that is used up or too old
    const ubyte TIMED_OUT = 11
    const ubyte LOST      = $80     ; the connection broke
    const ubyte NO_NET    = $81     ; no network, or no connection: socket.errno
    const ubyte NO_TICKET = $82     ; no handoff record: started by hand
    const ubyte BAD       = $83     ; a record we cannot take

    ; vapor.update: what the server's hello said of this program
    const ubyte UPDATE_NONE   = 0
    const ubyte UPDATE_THERE  = 1   ; the server has a newer one to download
    const ubyte UPDATE_NEEDED = 2   ; and this one is too old for anything else there

    ; who a D record goes to, besides a slot
    const ubyte TO_OTHERS = $ff
    const ubyte TO_ALL    = $fe

    ; services
    const ubyte DICE  = 1
    const ubyte TURN  = 2
    const ubyte TIMER = 3
    const ubyte CLOCK = 4

    ; member states (vapor.who_state)
    const ubyte M_EMPTY   = 0
    const ubyte M_IN_ROOM = 1
    const ubyte M_READY   = 2
    const ubyte M_LOADING = 3
    const ubyte M_PLAYING = 4
    const ubyte M_GONE    = 5

    const ubyte MEMBERS = 8         ; slots we keep track of
    const ubyte NAME = 13           ; a name and its 0
    const uword TIMEOUT = 600       ; jiffies that open(), the logins and quick() wait

    ; ---- set before open() or join() ----
    ubyte charset = 255             ; 255: PETSCII (1), or ISO (0) when the program is built in it
    ubyte link = vapor_platform.LINK    ; the link class
    ubyte hello_flags = 0           ; 1: send chat
    bool keep = false               ; write each new ticket to the handoff record
    uword ask_after = 20 * 60       ; jiffies without a record until the server is asked for a sign of life
    uword dead_after = 35 * 60      ; and until the connection is given up (TIMED_OUT); 0: never

    ; ---- what is known ----
    ubyte state = OFF
    ubyte status                    ; of the last login, answer or failure
    ubyte login_flags               ; 1 the account is claimed, 2 a room follows
    ubyte[NAME] player              ; our name
    uword room                      ; its id
    ubyte slot                      ; ours
    ubyte players                   ; the most the room takes
    ubyte room_flags                ; 1 private, 2 starts by itself, 4 a game is on
    ubyte[NAME] room_game           ; the game of the room
    ubyte[MEMBERS] who_state
    ubyte[MEMBERS] who_flags        ; 1 the host
    ubyte[MEMBERS * NAME] who_names
    long seed                       ; of S
    ubyte started                   ; players at S
    ubyte turn                      ; the slot that has it
    ubyte[20] credentials           ; device id (4) and secret (16), after login_guest()
    bool have_ticket                ; one that is not used yet
    bool have_credentials           ; vapor.credentials are a device's
    ubyte update                    ; the server's hello, of this program: 0, or UPDATE_THERE, UPDATE_NEEDED
    ubyte update_files              ; and how many files the newer build is

    ; ---- the record poll() gave ----
    ubyte kind
    ubyte size                      ; of data
    ^^ubyte data                    ; D: the game's bytes; V: the values; else the payload
    ubyte from                      ; D and V: the slot
    ubyte service                   ; V
    ubyte answer_to                 ; A: the request's type
    uword value                     ; A

    ; ---- inside ----
    const uword RXSIZE = 384
    ^^ubyte rx = memory("vapor_rx", RXSIZE, 0)
    ^^ubyte tx = memory("vapor_tx", 257, 0)
    uword rxpos                     ; where the first record starts
    uword rxlen                     ; bytes from there
    uword taken                     ; the size of the record that was given
    ubyte txn
    ubyte fd
    ubyte[8] ticket
    ubyte[4] address
    uword port
    ubyte[16] hostname
    ^^ubyte last_host               ; of the last open(), for reconnect()
    uword last_port
    uword heard                     ; the clock at the last record
    bool asked                      ; a sign of life was asked for since

    sub init() -> bool {
        ; -- find the network hardware.  A game that calls socket.init()
        ;    itself does not need this.
        if socket.init()
            return true
        status = NO_NET
        return false
    }

    ; ------------------------------------------------------------------
    ; the handoff record

    sub checkbyte(^^ubyte rec, ubyte first) -> ubyte {
        ubyte check = first
        ubyte i
        for i in 1 to 18 {
            check = (check << 1) | (check >> 7)
            check ^= rec[i]
        }
        return check
    }

    sub handoff() -> bool {
        ; -- take the ticket and the server's address out of the handoff
        ;    record, if a lobby client left one.  Call it before anything
        ;    else uses that memory (join() does).
        ^^ubyte rec = vapor_platform.handoff()
        if rec[0] != $56 or rec[1] != $41 or rec[2] != $50 or rec[3] != $52 or rec[4] != 1
            return false
        if checkbyte(rec, $56) != rec[19]
            return false
        ubyte i
        for i in 0 to 3
            address[i] = rec[5 + i]
        port = mkword(rec[10], rec[9])
        for i in 0 to 7
            ticket[i] = rec[11 + i]
        rec[0] = 0                  ; never found twice
        have_ticket = true
        return true
    }

    sub write_handoff() {
        ; -- the ticket and address we have, for a start after a crash
        ^^ubyte rec = vapor_platform.handoff()
        ubyte i
        rec[0] = 0
        rec[1] = $41
        rec[2] = $50
        rec[3] = $52
        rec[4] = 1
        for i in 0 to 3
            rec[5 + i] = address[i]
        rec[9] = lsb(port)
        rec[10] = msb(port)
        for i in 0 to 7
            rec[11 + i] = ticket[i]
        rec[19] = checkbyte(rec, $56)
        rec[0] = $56                ; last: half a record is never valid
    }

    sub clear_handoff() {
        ; -- done with the room: a later start is one by hand
        ^^ubyte rec = vapor_platform.handoff()
        if rec[0] == $56 and rec[1] == $41 and rec[2] == $50 and rec[3] == $52
            rec[0] = 0
    }

    ; ------------------------------------------------------------------
    ; connecting

    sub open(str host, uword hostport, str game, str client) -> bool {
        ; -- connect and say hello.  game: the game's name; client: the
        ;    program's name and version, for the server's log.
        if state != OFF
            close()
        if charset == 255
            charset = (('a' & $20) ^ $20) >> 5      ; 'a' is $61 in ISO, $41 in PETSCII
        fd = socket.create(socket.SOCK_STREAM)
        if fd == socket.INVALID_SOCKET {
            status = NO_NET
            return false
        }
        if not socket.connect(fd, host, hostport) {
            void socket.close(fd)
            status = NO_NET
            return false
        }
        last_host = host
        last_port = hostport
        rxpos = 0
        rxlen = 0
        taken = 0
        heard = vapor_platform.ticks()
        asked = false
        state = CONNECTED
        begin(T_HELLO)
        put(VERSION)
        put(charset)
        put(vapor_platform.MACHINE)
        put(link)
        putw(255)
        put(hello_flags)
        put(vapor_platform.columns())
        put(vapor_platform.rows())
        puts(game)
        puts(client)
        putn(&vapor_interface.id, 5)    ; the network interface this build is for
        if not end()
            return false
        if not wait_for(T_HELLO) {
            close()
            return false
        }
        ; the server's hello: version (1), largest record (2), idle time
        ; (1), server (str), and at the end what it has of this program
        update = UPDATE_NONE
        update_files = 0
        uword at = 4
        while at < size and data[at] != 0
            at++
        if at + 2 < size {
            update = data[at + 1]
            update_files = data[at + 2]
        }
        state = GREETED
        return true
    }

    sub join(str game, str client) -> bool {
        ; -- the whole way of a game that a lobby client started: the
        ;    handoff record, the connection, the login with the ticket.
        ;    True: logged in, and in the room if the ticket had a place
        ;    (vapor.state is ROOM, or PLAYING after a way back).
        ;    False: vapor.status says why; NO_TICKET when there is no record.
        if not handoff() {
            status = NO_TICKET
            return false
        }
        return rejoin(game, client)
    }

    sub rejoin(str game, str client) -> bool {
        ; -- the same with the ticket that the last login brought: the way
        ;    back after the connection was lost.
        if not have_ticket {
            status = NO_TICKET
            return false
        }
        dotted()
        if not open(hostname, port, game, client)
            return false
        have_ticket = false
        begin(T_LOGIN)
        put(2)
        putn(ticket, 8)
        if not login()
            return false
        if not have_ticket
            void wait_for(T_KEY)    ; the next ticket comes first
        return true
    }

    sub login_guest() -> bool {
        ; -- a new device: the server makes a guest account.  Its
        ;    credentials are in vapor.credentials then (20 bytes): keep
        ;    them on disk for login_device().
        begin(T_LOGIN)
        put(0)
        return login()
    }

    sub login_device(^^ubyte creds) -> bool {
        ; -- with 20 bytes of credentials from an earlier login_guest()
        ubyte i
        for i in 0 to 19
            credentials[i] = creds[i]
        have_credentials = true
        begin(T_LOGIN)
        put(1)
        putn(&credentials, 20)
        return login()
    }

    sub reconnect(str game, str client) -> bool {
        ; -- after the connection was lost (T_ERROR with LOST or
        ;    TIMED_OUT): connect again and log in, with the ticket of the
        ;    last login if there is one, else with the device's
        ;    credentials.  The server puts the player back in the place it
        ;    kept: vapor.state is ROOM or PLAYING then, as after join().
        if have_ticket
            return rejoin(game, client)
        if not have_credentials or last_host == 0 {
            status = NO_TICKET
            return false
        }
        if not open(last_host, last_port, game, client)
            return false
        begin(T_LOGIN)
        put(1)
        putn(&credentials, 20)
        return login()
    }

    sub login() -> bool {
        if not end()
            return false
        if not wait_for(T_LOGIN)
            return false
        if status != OK
            return false
        if login_flags & 2 != 0
            return wait_for(T_JOINED)
        return true
    }

    sub quick(str game) -> bool {
        ; -- for a game with no lobby client: join any open room of the
        ;    game, or make one.  True: in a room.
        begin(T_QUICK)
        puts(game)
        if not end()
            return false
        return wait_answer(T_QUICK)
    }

    sub close() {
        ; -- without a word (bye() says one)
        if state != OFF {
            void socket.close(fd)
            state = OFF
        }
    }

    sub bye() {
        ; -- leave the room, if in one, and the server
        if state != OFF {
            if state >= ROOM {
                begin(T_LEAVE)
                void end()
            }
            begin(T_BYE)
            void end()
            close()
        }
        if keep
            clear_handoff()
    }

    sub exit() {
        ; -- the game is over for this player.  Started by a launcher (a
        ;    lobby client that left a restart record): the ticket goes
        ;    into the handoff record, the place in the room is kept, and
        ;    the launcher is loaded again; this does not come back then,
        ;    and nothing of the program runs afterwards (no defer).  Call
        ;    leave() before it to give up the place.
        ;    Started by hand: the same as bye(), and it comes back.
        ;    A game that never was on the network may call it too: when a
        ;    launcher started it, that one is loaded again.
        if not restart.check() {
            bye()
            return
        }
        if state == OFF {
            ; never on the network: a game the launcher started without it
            restart.go()
        }
        if state >= LOBBY {
            if not have_ticket {
                begin(T_KEY)
                if end()
                    void wait_answer(T_KEY)
            }
            if have_ticket
                write_handoff()
            if state != OFF {
                begin(T_BYE)
                void end()
            }
        }
        close()
        socket.close_all()
        restart.go()
    }

    ; ------------------------------------------------------------------
    ; in the room

    sub ready(bool yes) {
        begin(T_READY)
        put(yes as ubyte)
        void end()
    }

    sub leave() {
        ; -- out of the room, back to the lobby; in a game: give up
        begin(T_LEAVE)
        void end()
        have_ticket = false         ; it was for the place
        if keep
            clear_handoff()
    }

    sub send(ubyte target, ^^ubyte bytes, ubyte count) -> bool {
        ; -- up to 254 bytes of the game's to a slot, TO_OTHERS or TO_ALL
        begin(T_DATA)
        put(target)
        putn(bytes, count)
        return end()
    }

    sub dice(ubyte count) {
        ; -- 1 to 16 random bytes: a V record for everyone
        begin(T_SERVICE)
        put(DICE)
        put(count)
        void end()
    }

    sub pass(ubyte target) {
        ; -- give the turn to a slot, or to the next member with $ff
        begin(T_SERVICE)
        put(TURN)
        put(target)
        void end()
    }

    sub timer(ubyte number, uword tenths) {
        ; -- timer 0 to 7: a V record for everyone when it runs out; 0 stops it
        begin(T_SERVICE)
        put(TIMER)
        put(number)
        putw(tenths)
        void end()
    }

    sub clock() {
        ; -- ask for the milliseconds since the start: a V record with 4 bytes
        begin(T_SERVICE)
        put(CLOCK)
        void end()
    }

    ; The result: outcome_begin(n), then n times outcome_slot(), then end().
    sub outcome_begin(ubyte count) {
        begin(T_OUTCOME)
        put(count)
    }

    sub outcome_slot(ubyte which, ubyte place, long score) {
        put(which)
        put(place)
        putl(score)
    }

    sub member_name(ubyte which) -> ^^ubyte {
        ; -- the name of the member in a slot (empty when there is none)
        if which >= MEMBERS
            which = 0
        return &who_names + which * NAME
    }

    ; ------------------------------------------------------------------
    ; records out: begin(type), put...(), end()

    sub begin(ubyte type) {
        tx[0] = type
        txn = 0
    }

    sub put(ubyte number) {
        if txn != 255 {
            tx[(txn as uword) + 2] = number
            txn++
        }
    }

    sub putw(uword number) {
        put(lsb(number))
        put(msb(number))
    }

    sub putl(long number) {
        putw(lsw(number))
        putw(msw(number))
    }

    sub puts(str text) {
        ; -- a string and its 0
        ubyte i = 0
        while text[i] != 0 {
            put(text[i])
            i++
        }
        put(0)
    }

    sub putn(^^ubyte bytes, ubyte count) {
        ubyte i
        if count != 0 {
            for i in 0 to count - 1
                put(bytes[i])
        }
    }

    sub end() -> bool {
        ; -- send the record; false: the connection is gone
        if state == OFF
            return false
        tx[1] = txn
        uword total = (txn as uword) + 2
        if socket.send_all(fd, tx, total) != total {
            lost(LOST)
            return false
        }
        return true
    }

    ; ------------------------------------------------------------------
    ; records in

    sub poll() -> ubyte {
        ; -- the next record's type, or 0 when there is none yet.  What
        ;    the record says is in the variables above; vapor.data and
        ;    vapor.size are its payload (for D and V: what follows the
        ;    slot).  T_ERROR also comes when the connection breaks:
        ;    vapor.state is OFF then and vapor.status says why.
        ;    Idle records are answered here and not given.
        repeat {
            if state == OFF
                return 0
            if taken != 0 {
                rxpos += taken
                rxlen -= taken
                taken = 0
                if rxlen == 0
                    rxpos = 0
            }
            if rxlen >= 2 {
                if rx[rxpos] & $80 != 0 {
                    ; an extended record: we never said we take those
                    lost(BAD)
                    kind = T_ERROR
                    return kind
                }
                uword need = (rx[rxpos + 1] as uword) + 2     ; the length first: 255 and 2 are more than a byte
                if rxlen >= need {
                    kind = rx[rxpos]
                    size = rx[rxpos + 1]
                    data = rx + rxpos + 2
                    taken = need
                    heard = vapor_platform.ticks()
                    asked = false
                    if handle()
                        return kind
                    continue
                }
            }
            if not fill() {
                if state != OFF
                    return 0
                kind = T_ERROR
                return kind
            }
        }
    }

    sub fill() -> bool {
        ; -- read what has come; false: nothing, or the connection is gone
        uword i
        if rxpos != 0 {
            ; the start of a record that is not whole: to the front
            if rxlen != 0 {
                for i in 0 to rxlen - 1
                    rx[i] = rx[rxpos + i]
            }
            rxpos = 0
        }
        uword count = socket.recv(fd, rx + rxlen, RXSIZE - rxlen)
        if count == socket.SOCKET_ERROR {
            if socket.errno != socket.EWOULDBLOCK {
                lost(LOST)
                return false
            }
            ; nothing: is the server still there?  It answers an idle record.
            if dead_after != 0 and state >= GREETED {
                uword quiet = vapor_platform.ticks() - heard
                if quiet > dead_after {
                    lost(TIMED_OUT)
                } else if quiet > ask_after and not asked {
                    asked = true
                    begin(T_IDLE)
                    put(0)
                    void end()
                }
            }
            return false
        }
        if count == 0 {
            lost(LOST)
            return false
        }
        rxlen += count
        return true
    }

    sub lost(ubyte why) {
        if state != OFF {
            void socket.close(fd)
            state = OFF
            status = why
        }
    }

    sub copy_name(^^ubyte target, ^^ubyte source, ubyte most) {
        ; -- a name out of a payload: no longer than we have room for
        ubyte i = 0
        while i < NAME - 1 and i < most and source[i] != 0 {
            target[i] = source[i]
            i++
        }
        target[i] = 0
    }

    sub handle() -> bool {
        ; -- take what a record says; false: not one for the game
        ubyte i
        when kind {
            T_IDLE -> {
                if size != 0 and data[0] == 0 {
                    begin(T_IDLE)
                    put(1)
                    putn(data + 1, size - 1)
                    void end()
                }
                return false
            }
            T_DATA -> {
                if size == 0
                    return false
                from = data[0]
                data += 1
                size--
            }
            T_SERVICE -> {
                if size < 2
                    return false
                service = data[0]
                from = data[1]
                data += 2
                size -= 2
                if service == TURN and size != 0
                    turn = data[0]
            }
            T_ANSWER -> {
                if size < 4
                    return false
                answer_to = data[0]
                status = data[1]
                value = mkword(data[3], data[2])
                if answer_to == T_LEAVE and status == OK {
                    state = LOBBY
                    have_ticket = false     ; it was for the place
                }
            }
            T_WHO -> {
                if size < 4
                    return false
                i = data[0]
                if i < MEMBERS {
                    who_state[i] = data[1]
                    who_flags[i] = data[2]
                    copy_name(&who_names + i * NAME, data + 3, size - 3)
                }
            }
            T_STARTED -> {
                if size < 6
                    return false
                seed = mklong(data[3], data[2], data[1], data[0])
                started = data[4]
                turn = data[5]
                state = PLAYING
                ; no W comes for this: every member is playing
                for i in 0 to MEMBERS - 1 {
                    if who_state[i] != M_EMPTY
                        who_state[i] = M_PLAYING
                }
            }
            T_OUTCOME -> {
                if size < 2
                    return false
                status = data[0]
                state = ROOM
                ; nor for this: the room is as before the game, nobody ready
                for i in 0 to MEMBERS - 1 {
                    if who_state[i] == M_PLAYING
                        who_state[i] = M_IN_ROOM
                }
            }
            T_JOINED -> {
                if size < 5
                    return false
                room = mkword(data[1], data[0])
                slot = data[2]
                players = data[3]
                room_flags = data[4]
                copy_name(&room_game, data + 5, size - 5)
                for i in 0 to MEMBERS - 1 {
                    who_state[i] = M_EMPTY
                    who_flags[i] = 0
                    who_names[i * NAME] = 0
                }
                state = ROOM
                if room_flags & 4 != 0
                    state = PLAYING         ; back in a game that went on
            }
            T_LOGIN -> {
                if size < 3
                    return false
                status = data[0]
                login_flags = data[1]
                copy_name(&player, data + 2, size - 2)
                if status == OK and state < LOBBY
                    state = LOBBY
            }
            T_KEY -> {
                if size == 21 and data[0] == 0 {
                    for i in 0 to 19
                        credentials[i] = data[1 + i]
                    have_credentials = true
                }
                if size == 17 and data[0] == 1 {
                    for i in 0 to 7
                        ticket[i] = data[1 + i]
                    for i in 0 to 3
                        address[i] = data[11 + i]
                    port = mkword(data[16], data[15])
                    have_ticket = true
                    if keep
                        write_handoff()
                }
            }
            T_ERROR -> {
                if size != 0
                    lost(data[0])
                else
                    lost(LOST)
            }
        }
        return true
    }

    sub wait_for(ubyte type) -> bool {
        ; -- poll until a record of this type has come.  False: the
        ;    connection is gone, or nothing came in time (TIMED_OUT).
        uword since = vapor_platform.ticks()
        repeat {
            ubyte got = poll()
            if got == type
                return true
            if got == T_ERROR
                return false
            if got != 0 {
                since = vapor_platform.ticks()
            } else {
                if vapor_platform.ticks() - since > TIMEOUT {
                    status = TIMED_OUT
                    return false
                }
                vapor_platform.pause()
            }
        }
    }

    sub wait_answer(ubyte type) -> bool {
        ; -- poll until the request of this type is answered; true: with ok
        repeat {
            if not wait_for(T_ANSWER)
                return false
            if answer_to == type
                return status == OK
        }
    }

    sub dotted() {
        ; -- the server's address as text, in hostname
        ubyte at = 0
        ubyte i
        for i in 0 to 3 {
            ubyte part = address[i]
            if part >= 100 {
                hostname[at] = $30 + part / 100
                at++
            }
            if part >= 10 {
                hostname[at] = $30 + (part / 10) % 10
                at++
            }
            hostname[at] = $30 + part % 10
            at++
            hostname[at] = $2e
            at++
        }
        hostname[at - 1] = 0
    }
}
