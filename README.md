# vapor: the Prog8 client library

The core client of the [Vapor protocol](docs/PROTOCOL.md) for a game
written in Prog8: the part a game needs to take its place in a room, play
and report the result.  It is a p8lib package (`vapor`) on top of the
`socket` library and the [`restart`](https://github.com/p8ug/prog8restart) library, for the C64 (Ultimate, UCI) and the Commander X16
(Calypso, or ZiModem).  `vapor_lobby`, for a lobby client, is the second
module.

```
p8lib install p8ug/prog8vapor
```

The server (`vapord`), the lobby client players load and example games are
in the `vapord` repository; `docs/PROTOCOL.md` here is a copy of its
protocol, the version this library speaks.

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

## For a lobby client: `vapor_lobby`

`%import vapor_lobby` adds what the protocol's full profile needs on top:
a game does not import it.  A request is sent, and its answer comes
through `vapor.poll()` like everything else: a list's entries one by one,
then `T_ANSWER` with the request's type in `vapor.answer_to` and the
list's total in `vapor.value`.  For a record that `poll()` gave, a
routine takes it apart into the module's variables (good until the next
`poll()`).

| Subroutine | |
|---|---|
| `games(first, count)` | The games for this machine: `T_GAME` records.  `game()` gives `name`, `title`, `least`, `most`, `flags`, `link`, `record`, `filesize`, `online` |
| `rooms(first, count, game)` | A game's open rooms: `T_ROOM` records.  `room()` gives `id`, `title`, `name` (the game), `members`, `most`, `flags` |
| `scores(first, count, around, game)` | A score table: `T_SCORE` records.  `score()` gives `rank`, `points`, `name` |
| `create(flags, players, game, room)`, `join(id, code)`, `quick(game)` | Into a room: `T_JOINED`, the members, then the answer.  `joined()` gives `name` (the game), `title` (the room), `text` (a private room's code) |
| `start()` | The host starts the game |
| `rename(name)` | The player's name: `T_LOGIN` with it, then the answer (status 4 taken, 5 not a name) |
| `pair()` | Ask for a pairing code, to claim the device on the server's web page: `T_PAIR`, then the answer (status 1: claimed already).  `pair_code()` gives `text` (the code) and `seconds`.  When the player has typed it there, a `T_LOGIN` comes with the name, and `vapor.login_flags` has 1 |
| `say(channel, player, line)` | Chat to `LOBBY`, `ROOM` or a `PLAYER`.  `message()` takes a `T_MESSAGE` apart: `channel`, `name`, `text`.  Set `vapor.hello_flags` to 1 before connecting |
| `start_game(program, launcher) -> bool` | Hand the place over and load the game: a ticket into the handoff record, bye, a restart record that names `launcher` (this program), and `program` is loaded.  Returns only when that failed |
| `back(client) -> bool` | At the lobby client's start: log in with the ticket a game left.  False with `NO_TICKET`: started by hand |

Not there yet: downloads.

## Licence

MIT (`LICENSE`).
