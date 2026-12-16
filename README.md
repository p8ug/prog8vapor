# Vapor for Prog8: the API and the Vapor Client

Two things for the C64 (Ultimate, UCI) and the Commander X16 (Calypso, or
ZiModem), which speak the [Vapor protocol](docs/PROTOCOL.md) to a Vapor
server:

- **The Vapor API** (`src/`, the p8lib package `vapor`): what a game is
  built with to take its place in a room, play and report the result.

  ```
  p8lib install p8ug/prog8vapor
  ```

- **The Vapor Client** (`client/`): the program a player loads, the
  lobby.  It logs in, lists the games, makes a match and starts the game.

The server (`vapord`) and example games are in the `vapord` repository;
`docs/PROTOCOL.md` here is a copy of its protocol, the version these
speak.  The rest of this page is the API.

In the demo's C64 build the library is about 7 KB, with its two record
buffers (384 and 257 bytes).

## A game

```prog8
%import textio
%import vapor

main {
    sub start() {
        if not vapor.init()                         ; the network hardware
            return
        defer socket.close_all()
        if not vapor.join("mygame", "mygame 1.0")   ; the lobby client's ticket
            return                                  ; vapor.status says why
        vapor.ready(true)
        repeat {
            when vapor.poll() {
                vapor.T_STARTED -> { ... }          ; vapor.seed, vapor.turn
                vapor.T_DATA -> { ... }             ; vapor.from, vapor.data, vapor.size
                vapor.T_OUTCOME -> { ... }          ; the result is in
                vapor.T_ERROR -> return             ; the connection is gone
            }
            ...
            void vapor.send(vapor.TO_OTHERS, &move, 3)
        }
    }
}
```

`vdemo.p8` in the `vapord` repository (`p8/demo`) is a whole one.

## One build for each network interface

A program is built for one network interface: the socket library has a
driver for each (UCI on the C64, Calypso on the X16), picked by the
`socket_platform.p8` that comes first in `-srcdirs`.  The API says in its
hello which one the build is for, with the id that `vapor_interface.p8`
has: `UCI64` and `CALY1` are the ones in `src/c64` and `src/cx16`.
`CALY1` is the Calypso's network calls (`NET.BIN`), whichever card is
behind them: with `NETZI.BIN` the same build runs on the X16's ZiModem
serial card, so the X16 needs one build only.  A build for another
interface (the socket library's own ZiModem driver would be `ZIMD1`)
puts its own `vapor_interface.p8` beside its `socket_platform.p8`, in a
directory that comes before the library's.  The server offers a
player the games that are registered with a build for the interface the
player's Vapor Client has, and that is the build the Vapor Client starts
(`docs/PROTOCOL.md`, "Network interfaces").

## Rules

- **`poll()` never waits**, and must be called every few seconds at
  least, in a game too: it answers the server's idle records, and a
  client that is silent for a minute is closed.  On a C64 Ultimate a
  `poll()` that finds nothing takes about 40 ms.
- **A server that vanishes is noticed.**  When nothing has come for 20
  seconds `poll()` asks the server for a sign of life, and after 35 it
  gives the connection up: `T_ERROR` with `status` `TIMED_OUT`
  (`vapor.ask_after` and `vapor.dead_after`, in jiffies; 0 for never).
- **The payload is good until the next `poll()`**: `vapor.data` points
  into the receive buffer.
- **`join()` first.**  It looks for the handoff record before anything
  else may use that memory (the end of the cassette buffer on the C64,
  of golden RAM on the X16), and clears it.  With `vapor.keep = true`
  the library writes each new ticket back there, so a game that crashed
  and is run again is back in its place; such a game must leave those 20
  bytes alone.
- **Text** (the game's name, players' names) is in the character set of
  `vapor.charset`; the server converts.  The default is PETSCII (lower
  case / upper case), or ISO when the program is built with p8c's
  `-encoding iso`.  With `%encoding iso` in the game's module, or a game
  in the upper case / graphics set, set it before `join()`: 0 ISO, 3
  upper case / graphics.
- **Record types are ASCII**: compare with `vapor.T_...`, not with
  character literals.

## The API

Before `join()` or `open()`: `charset`, `link` (the link class, see the
protocol; 4 by default, 5 for a C64 Ultimate at 64 MHz), `hello_flags`
(1: send chat), `keep`.

| Subroutine | |
|---|---|
| `init() -> bool` | `socket.init()`.  A game that calls that itself does not need it |
| `join(game, client) -> bool` | The handoff record, the connection, the hello, the login with the ticket.  True: logged in, and in the room (`state` is `ROOM`, or `PLAYING` when the game went on meanwhile).  False: `status`, `NO_TICKET` when there is no record |
| `rejoin(game, client) -> bool` | The same with the ticket that the last login brought: the way back after `T_ERROR` with `status` `LOST` |
| `reconnect(game, client) -> bool` | The way back after `T_ERROR` with `LOST` or `TIMED_OUT`: with the ticket of the last login if there is one, else with the device's credentials (a game that was started by hand).  The server puts the player back in the place it kept |
| `open(host, port, game, client) -> bool` | Without a ticket: connect and say hello |
| `login_guest() -> bool` | A new guest account; its 20 bytes of credentials are in `vapor.credentials` |
| `login_device(credentials) -> bool` | With such credentials, kept on disk |
| `quick(game) -> bool` | Join any open room of the game, or make one |
| `ready(yes)` | The game is loaded and can start |
| `send(to, bytes, count) -> bool` | Up to 254 bytes to a slot, `TO_OTHERS` or `TO_ALL` |
| `dice(count)`, `pass(slot)`, `timer(number, tenths)`, `clock()` | The server's services; the answer is a `T_SERVICE` record |
| `outcome_begin(n)`, `outcome_slot(slot, place, score)` n times, `end()` | The result as this member saw it |
| `leave()` | Out of the room (in a game: give up) |
| `bye()` | Leave the room and the server, close |
| `exit()` | The end of the game for this player.  Started by a launcher that left a [restart record](https://github.com/p8ug/prog8restart/blob/main/docs/RESTART.md): the ticket goes into the handoff record, the place in the room is kept, the launcher is loaded again, and this does not return (nothing of the program runs afterwards, no `defer` either).  After `leave()`: the same without the place.  Started by hand: `bye()`, and it returns |
| `poll() -> ubyte` | The next record's type, or 0 |
| `member_name(slot)` | A member's name |
| `begin(type)`, `put()`, `putw()`, `putl()`, `puts()`, `putn()`, `end()` | Any other record of the protocol |

What `poll()` gives, and what is set then:

| Type | |
|---|---|
| `T_WHO` | a member changed: `who_state[slot]`, `who_flags[slot]` (1 the host), `member_name(slot)`; the slot is `data[0]` |
| `T_STARTED` | the game begins: `seed`, `started` (players), `turn`; `state` is `PLAYING` |
| `T_DATA` | a member's bytes: `from`, `data`, `size` |
| `T_SERVICE` | `service`, `from`, and its values in `data`, `size`; for the turn, `turn` is set |
| `T_OUTCOME` | the result: `status` (0 agreed), `data[1]` entries of slot, place, score (4) from `data[2]`; `state` is `ROOM` |
| `T_ANSWER` | a request is answered: `answer_to`, `status`, `value` |
| `T_JOINED` | in a room: `room`, `slot`, `players`, `room_flags` |
| `T_LOGIN`, `T_KEY` | the account (`player`), a new ticket: taken care of |
| `T_ERROR` | the server closed the connection, or it broke: `state` is `OFF`, `status` the server's, or `LOST` |
| others | records the library does not know (`T_MESSAGE`, ...): the payload is in `data`, `size` |

`status` values of the library's own: `LOST` ($80), `NO_NET` ($81, see
`socket.errno`), `NO_TICKET` ($82), `BAD` ($83, a record it cannot take).

## The Vapor Client

`client/` is the program players load, the lobby (`client/README.md`).
It and its module `vapor_lobby` are not part of what a game gets from
this package.

## Licence

MIT (`LICENSE`).
