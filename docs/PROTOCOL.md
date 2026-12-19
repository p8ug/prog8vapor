# The Vapor protocol, version 1 (draft)

Between a client on a retro computer and `vapord` (the server): the client
logs in, finds or makes a room for a game, and plays in it; the server
relays the game's records between the room's members and adds a few
services (a seed, dice, turns, timers, results and score tables).  The
server knows nothing about a game's rules.

This is a draft.  `vapord/` implements it (`python3 -m vapord`), but for
login method 3; `vapord/client.py` is a client
in Python, and `tests/test_vapord.py` tries both.  `p8/` is the core
client for games in Prog8 (`p8/README.md`).
[Open points](#open-points) lists what must still be tried on hardware.

## What it is built for

- **One TCP connection, made by the client** (port 8665).  The network
  hardware in view (the Ultimate's UCI, the X16's Calypso, ZiModem) has
  TCP out everywhere, and UDP and listening only in places.  Lobby, game
  records and downloads share the one connection.
- **Small binary records** that a 6502 parses with 8 bit indexes.  Nothing
  is found by looking for text.
- **Slow and fast links**, from 2400 baud to over 200 KB/s: a client says
  how fast its link is, a game says what it needs.
- **A client that polls.**  A read can cost 40 ms (C64 Ultimate) and WiFi
  can stall for two seconds: the server sends what it has in one piece,
  and nothing here needs an answer within less than several seconds.
- **No encryption.**  None of the hardware has TLS.  See [Accounts](#accounts).

## Records

Everything, both ways, is a record.

| Bytes | Base record | Extended record |
|---|---|---|
| 1 | the type, an ASCII character (bit 7 clear) | the type with bit 7 set |
| then | 1 byte: the number of payload bytes | 2 bytes: that number, low byte first |
| n | the payload, 0 to 255 bytes | the payload, up to 65535 bytes |

The type of a record is the low 7 bits of its first byte; bit 7 only says
how long the length is.

**Extended records are reserved.**  A side sends one only when the other
has said, in its hello, that it takes records that long, and in this
version only for `D` (game data) and `B` (a block of a file).  A client
that says 255 never receives one, and need not have the code.  A client
that does see one it has no use for skips it by its length.

Numbers in a payload are binary, low byte first.  A **string** is its
characters and then a 0 byte, always, so that a client can use it where it
lies in the buffer.  In the tables below `(n)` is a number of n bytes and
`str` a string.

A record whose type the receiver does not know is skipped; the server also
answers it with `A`, status 8.

## Text

The hello says which character set the client has.  From then on every
string, in both directions, is in that character set: the server converts.
A character the client lacks becomes `?`.

| Value | Character set | Notes |
|---|---|---|
| 0 | ASCII / ISO (the Commander X16 in ISO mode) | |
| 1 | PETSCII, the lower case / upper case set | as in prog8nkd |
| 2 | PETSCII with the OSCII font | as in prog8nkd |
| 3 | PETSCII, the upper case / graphics set | every letter becomes $41-$5a |

**Names** (of players, games and rooms) are 1 to 12 of `a-z 0-9 _ -`,
starting with a letter.  The server makes them lower case, so that they
can be shown, and compared, on every machine.  Other text (a game's title,
a chat line) is printable ASCII, $20-$7e.

## A connection

```
connected --H--> greeted --L--> lobby --C/J/Q--> room --S--> playing
                                  ^                |            |
                                  +-------X--------+<----O------+
```

| State | The client may send |
|---|---|
| connected | `H` |
| greeted | `L` |
| lobby | `N P G R C J Q K M O T F` |
| room | `X Y S K M D V`, and `G R T` |
| playing | `X M D V O` |
| any, after the hello | `I Z` |

A request in the wrong state is answered with `A`, status 1.

**Answers.**  `H` and `L` are answered by a record of the same type.  `D`,
`I` and `Z` have no answer.  `V` is answered by a `V` record, or by `A`
when it is refused (and for the timer, whose `V` comes later).  Every
other request is answered by exactly one `A`,
which comes last: what the request produced (the entries of a list, a
`J`, a `K`) comes before it.  Requests are answered in the order they were
sent.

Records that nobody asked for can come at any time between them: `W`, `S`,
`D`, `V`, `O`, `M`, `L`, `I`, `E`.  A client's reader takes every record
as it comes and never assumes that the next one is its answer.

### Status

One table for `A`, `L` and `E`:

| Value | Meaning |
|---|---|
| 0 | ok |
| 1 | not allowed now (the wrong state, not the host, not your turn) |
| 2 | not found (no such game, room, player, file) |
| 3 | full |
| 4 | taken (a name) |
| 5 | not usable (a bad name or argument, a malformed record) |
| 6 | the client does not meet what the game needs (link class, record size, machine) |
| 7 | too many, too often |
| 8 | not supported (a record type, a login method, a service) |
| 9 | expired or wrong (a ticket, a pairing code, a device secret) |
| 10 | another protocol version, or a client program too old for this server (see [Updating a client program](#updating-a-client-program)) |
| 11 | timed out |
| 12 | the server is going down |
| 13 | replaced: the account logged in on another connection |
| 14 | banned |

## Client to server

### `H` hello

First, once.

| Field | |
|---|---|
| version (1) | 1 |
| character set (1) | see [Text](#text) |
| machine (1) | 0 other, 1 C64, 2 C128, 3 Commander X16, 4 MEGA65; more as clients appear |
| link class (1) | see [Link classes](#link-classes); 0 unknown |
| largest record (2) | the most payload bytes the client takes: 255, or more for extended records |
| flags (1) | 1: send me chat (`M`) |
| columns (1), rows (1) | of the screen |
| game (str) | a game's name, or empty.  A client built into a game gives the game: its lists, its lobby chat and its scores are that game's only.  A game the server does not have: `E`, status 2 |
| client (str) | the client program's name and version, as `vapor 0.2`: for the server's log, and for [updating it](#updating-a-client-program) |
| interface (5) | the id of the network interface the program is built for, see [Network interfaces](#network-interfaces): five characters of ASCII, not a string (no 0 after it).  A hello may end before it: then the server knows the machine only |

### `L` login

| Method (1) | Then | |
|---|---|---|
| 0 | nothing | a new device: the server makes a guest account and sends its credentials in `K` before the `L` answer |
| 1 | device id (4), secret (16) | a device that has credentials |
| 2 | ticket (8) | a ticket from `K`, see [Handing over to a game](#handing-over-to-a-game) |
| 3 | | reserved (challenge and response) |

A login that fails is answered with `L` and its status, and may be tried
again; the third failure closes the connection (`E`).

### Lobby

| Type | Payload | |
|---|---|---|
| `N` name | name (str) | Choose the player's name.  An `L` with the new name comes before the `A` |
| `P` pair | none | Ask for a pairing code, see [Accounts](#accounts).  A `P` comes before the `A` |
| `G` games | first (2), count (1) | List games for this client's machine, `count` of them from number `first`: a `G` for each, then `A` with the total in its value |
| `R` rooms | first (2), count (1), game (str) | List the open rooms of a game (empty: of every game, or of the hello's game): an `R` for each, then `A` with the total |
| `C` create | flags (1), players (1), game (str), room (str) | Make a room and join it.  Flags: 1 private (not listed, joined by code), 2 start by itself when everyone is ready.  Players: the most, 0 for the game's own.  Room: its name, empty for the player's |
| `J` join | room id (2), code (str) | Join a room: by its id (code empty), or a private one by its code (id 0) |
| `Q` quick | game (str) | Join any open room of the game that has a place, or make one (which starts by itself) |
| `T` table | first (2), count (1), which (1), game (str) | Scores of a game: `which` 0 from the top, 1 around this player.  A `T` for each, then `A` with the total |
| `U` about | width (1), game (str) | What a game is: its text in lines of at most `width` characters (16 to 120), a `U` for each, at most 12, then `A` with their number.  In a room too |
| `F` file | offset (4), game (str), number (1) | Download a file of the game's build for this client's machine and interface, from that offset (0, or where a broken download stopped): an `F`, then `B` records, then `A`.  Number: which of the build's files, 0 the program; a request may end before it, and means 0 |

`C`, `J` and `Q` are answered with `J` and a `W` for each member, then
`A`; or with `A` alone and why not.

### Room and game

| Type | Payload | |
|---|---|---|
| `X` leave | none | Leave the room, back to the lobby.  During a game: give up |
| `Y` ready | 1 ready, 0 not (1) | Sent by the program that will play: see [Handing over to a game](#handing-over-to-a-game) |
| `S` start | none | The host: start the game.  Needs everyone ready and the game's least number of players |
| `K` ticket | none | Ask for a ticket: a `K` comes before the `A` |
| `D` data | to (1), the game's bytes | Relay to: a slot (0 ...), `$ff` every other member, `$fe` every member and the sender too |
| `V` service | service (1), its arguments | See [Services](#services) |
| `O` outcome | n (1), then n times: slot (1), place (1), score (4) | The game's result as this client saw it.  See [Results](#results) |
| `M` message | channel (1), [name (str)], text (str) | Chat.  Channel 0 the lobby, 1 the room, 2 one player, whose name then comes first.  Text: at most 120 characters.  The sender gets no `M` of its own line, only the `A`.  More than 5 lines in 10 seconds: status 7 |

### Any time

| Type | Payload | |
|---|---|---|
| `I` idle | 0 ask or 1 answer (1), up to 8 bytes | The receiver of an ask sends the same bytes back as an answer |
| `Z` bye | none | The client is leaving; the server closes.  Do not rely on closing alone |

## Server to client

| Type | Payload | |
|---|---|---|
| `H` hello | version (1), largest record (2), idle time in seconds (1), server (str), update (1), files (1) | The answer to `H`.  Another version: `E` with status 10 instead.  Update and files: of the client program itself, see [Updating a client program](#updating-a-client-program); a hello from an older server ends before them |
| `K` key | kind (1), then by kind | Kind 0, credentials: device id (4), secret (16); the client keeps them (on disk).  Kind 1, a ticket: ticket (8), seconds it lasts (2), the server's IPv4 address (4) and port (2) to use it at |
| `L` login | status (1), flags (1), name (str) | The answer to `L`, and again whenever the account changes (a new name, claimed on the web).  Flags: 1 the account is claimed; 2 a place in a room was kept and is taken again: `J` and the `W`s follow (in a login's answer only) |
| `P` pair | seconds it lasts (2), code (str) | A pairing code to type into the web page |
| `G` game | flags (1), least players (1), most players (1), link class (1), largest record (2), file size (4), players online (2), game (str), title (str), files (1), version (2) | One game of a list.  Flags: 1 can be downloaded, 2 has a score table, 4 low scores are better, 8 the program is also a game without the network when it is started without a ticket (alone, or for players at one machine).  Link class and largest record: what the game needs.  Title: at most 24 characters.  File size: of all the files of the build for this client that the server has, 0 when it has none.  Files: how many they are.  Version: a number that is another when one of them changed |
| `R` room | room id (2), flags (1), players (1), most players (1), game (str), room (str) | One room of a list.  Flags: 2 a game is being played |
| `J` joined | room id (2), your slot (1), most players (1), flags (1), game (str), room (str), code (str) | You are in this room.  Flags as in `C`, and 4: a game is on and you are playing (back after a lost connection).  Code: of a private room, else empty |
| `W` who | slot (1), state (1), flags (1), name (str) | A member of your room: for every member after `J`, and at each change.  Flags: 1 the host |
| `S` started | seed (4), players (1), first slot (1) | The game begins.  The seed is the same for everyone; first slot: who has the turn |
| `D` data | from (1), the game's bytes | A member's `D`, with the slot it came from |
| `V` service | service (1), slot (1), values | See [Services](#services) |
| `O` outcome | status (1), n (1), then n times: slot (1), place (1), score (4) | The game is over.  Status 0: everyone agreed; 1: they did not |
| `T` score | rank (2), score (4), name (str) | One line of a score table |
| `M` message | channel (1), name (str), text (str) | Chat.  Channel 3: a notice of the server's (name empty) |
| `U` about | text (str) | One line of a game's text |
| `F` file | size (4), crc (2), file (str) | The file that follows, whole: its size, CRC-16/XMODEM and the name to save it under |
| `B` block | bytes of the file | Until `size` minus the offset have come |
| `A` answer | type (1), status (1), value (2) | The end of the answer to a request of that type.  Value: a list's total, else 0 |
| `E` error | status (1), text (str) | The server gives up on this connection, and closes it |
| `I` idle | as from the client | |

Member states in `W`:

| Value | State |
|---|---|
| 0 | the slot is empty (the member left) |
| 1 | in the room, not ready |
| 2 | ready |
| 3 | loading: a ticket is out, the place is kept |
| 4 | playing |
| 5 | gone: the connection was lost, the place is kept for a while |

## Link classes

What a client's link moves towards the client, at least:

| Class | Bytes a second | Such as |
|---|---|---|
| 1 | 200 | 2400 baud |
| 2 | 800 | 9600 baud |
| 3 | 3000 | 38400 baud |
| 4 | 8000 | ZiModem at 230400 baud; a C64 Ultimate at 1 MHz |
| 5 | 100000 | a C64 Ultimate at 64 MHz; a MEGA65's Ethernet |

The client says its class in the hello (its driver knows the speed); 0 is
taken as 1.  A game's entry says the class it needs.  A client below it
cannot join the game's rooms (status 6).

The server holds back what a slow client did not ask for.  When more
waits for a client than its link moves in two seconds, chat is dropped,
the oldest first.  Game records
(`D`, `V`, `S`, `O`, `W`) are never dropped: a client that cannot keep up
with them for 30 seconds is closed with `E`.

## Network interfaces

A machine reaches the network through one of several pieces of hardware,
and a program is built for one of them: the same game is a different file
for each driver it is built on.  So a game is
registered with a build for each machine and interface it supports, and a
client says in its hello which interface it has.  From then on the server
shows it the games that have a build for it, lets it into the rooms of
those only (status 8 otherwise), and sends that build when it asks for the
game's file.  The Vapor Client starts games; they are built for the
interface it is itself built for.

An interface's id is five characters, capital letters and digits, made to
be recognised: a name, and at the end a character that counts the variants
of one kind (another address, a clone with quirks of its own), `SWFT0` to
`SWFTZ`.  The registry:

| Id | |
|---|---|
| `UCI64` | the Ultimate Command Interface: C64 Ultimate, Ultimate 64, 1541 Ultimate |
| `CALY1` | the Calypso's network calls (`NET.BIN`) on a Commander X16: the Calypso, or with `NETZI.BIN` the ZiModem serial card |
| `ZIMD1` | a build on the ZiModem driver itself, for the serial card of a Commander X16 at IO4 (`$9F80`); not needed where `NETZI.BIN` is |
| `M65E1` | the MEGA65's Ethernet with mega-ip (the socket library's `ETHML.BIN`) |

More as drivers appear (`WIC64`, `SWFT0` ...).  An id the server does not
know is not an error: there is just no game with a build for it yet.

## Accounts

A device is an account before it is anybody's:

1. A client without credentials logs in with method 0.  The server makes a
   guest account (named `guest` and a number), and sends the device's id
   and secret in `K`.  The client stores them and logs in with method 1
   from then on.
2. The player may choose a name with `N` and play as a guest for good.
3. To claim the account, the client asks for a code with `P` and shows it
   (6 of `A-Z 2-9` without `I` and `O`, good for 10 minutes; a device has
   one code at a time, and a code works once).  The player types it into
   the server's web page with a name and a password, which ties the device
   to a web account.  The client gets an `L` with the claimed flag and the
   name.

On the web page a name that nobody has claimed makes the device's own
account the web account: it takes the name and the password, and keeps its
scores.  A name that is somebody's, with its password, adds the device to
that account: one web account can have several devices, which share its
name and scores (of two scores for a game, the account's own stays).  The
device's connection is the account's from that moment, and a connection
the account had elsewhere is closed (`E`, status 13).

`P` is for the lobby, not for a room, and a device that is claimed gets
status 1.  A client that came with a ticket can ask too: a ticket knows
its device.

The web page is the server's own (`python3 -m vapord --web PORT`, 8680
unless told otherwise; 0 for none): one form, over plain HTTP like the
rest, with ten tries a minute for an address.  A password is kept as a
salted scrypt hash.

A second login of an account closes the first with `E`, status 13.  That
is what lets a game log in while the lobby's old connection has not yet
been noticed dead.

The secret crosses the network in the clear, each time.  Somebody who can
read the player's network can take the account.  Method 3 is reserved for
a challenge and response that keeps the secret off the wire; nothing
without TLS stops somebody who can change the traffic.  The server limits
how often an address may use method 0.

## Rooms

A room is for one game.  Its members have slots, 0 up to the most players
less one; a slot stays a member's until it leaves.  The member who made
the room is the host; when the host leaves, the lowest slot is.

The game starts when the host sends `S`, or by itself when the room was
made that way and everyone is ready.  Everyone gets `S` and is playing.
After the result (`O`) the room is as before the game, nobody ready.  `S`
and `O` change every member's state at once: no `W` comes for that.
Nobody can join while a game is on (status 1).

A client can only join a room whose game is for its machine and whose
needs it meets.  So every member of a room can take every record the game
sends.

`D` goes to members that are ready or playing: the programs that know the
game.  The server keeps the order of each sender's records; records sent
to `$fe` reach every member in one same order.

**A lost connection.**  A playing member whose connection is lost is
`gone`, and its place is kept for 120 seconds.  The others are told with
`W` and decide for themselves (wait, go on, end the game).  Records sent
meanwhile are not kept for it.  It comes back by logging in again, with
its ticket (below) or its credentials; then it is `playing` again.

## Handing over to a game

The lobby client and the game are often two programs: the first finds the
room, then loads the second over itself.  A ticket carries the place in
the room from one to the other.

1. In the room, the lobby client sends `K`.  The answer has a ticket, how
   long it lasts (300 seconds, for a slow disk drive) and the address to
   use it at.
2. It writes the [handoff record](#the-handoff-record), sends `Z`, and
   loads the game.  Its place is `loading`.
3. The game's Vapor library finds the record, takes it out, connects to
   that address, and sends its hello (with the game's name) and `L` with
   method 2.
4. The server answers `L`, then a new ticket in `K`, then `J` and the
   `W`s: the game is in the room.  When it is ready to play it sends `Y`.

A ticket works once.  The new one of step 4 is for coming back: after a
lost connection, or after the game itself was started again (below).  Each
login with a ticket gives the next.  So a game needs no credentials, no
disk access and no lobby code: `H`, `L`, `Y`, `D` and the records it
reads.

A ticket that carries a place in a room is good only with a hello that
names that room's game, or none (a lobby client); with another game's it
is refused (status 9).

**Back to the lobby client.**  The same the other way: a game that ends
writes the handoff record with the ticket it has (the one of its login,
or a new one from `K`), sends `Z`, and starts the lobby client again
(the [restart record](https://github.com/p8ug/prog8restart/blob/main/docs/RESTART.md) is how).  Its place is `loading` meanwhile.  The
lobby client logs in with the ticket and is in the room (`L` with flag 2,
`J`, the `W`s), ready for another game or to leave.  A game that left the
room first (`X`) asks for a ticket in the lobby: the lobby client is then
logged in, with no room.

A ticket asked for in the lobby (not in a room) carries the account only:
for a game with a score table and no room.

**Without the ticket.**  If the record is not there (something overwrote
it, the machine was reset), there are two ways back while the place is
kept (`loading` or `gone`):

- The game logs in with the device's credentials, if it has the code for
  that.  When the account has a place kept in a room of the hello's game,
  the server puts it there, as with the ticket.
- The player starts the lobby client again.  When its account has a place
  kept, the server puts it in that room after the login (`J` and the
  `W`s follow the `L`), and the client can hand over again with `K`.  This
  needs nothing of the game.

A game with its own lobby needs none of this: it stays connected, and
sends `Y` itself.

### The handoff record

At an address that this document fixes for each machine, so that a lobby
client and a game built with different libraries, or in different
languages, agree.

| Offset | Bytes | |
|---|---|---|
| 0 | 4 | `VAPR` in ASCII ($56 $41 $50 $52) |
| 4 | 1 | the layout's version: 1 |
| 5 | 4 | the server's IPv4 address |
| 9 | 2 | its port, low byte first |
| 11 | 8 | the ticket |
| 19 | 1 | the check byte |

The check byte: start with 0; for each of the 19 bytes before it, rotate
the check left by one bit (bit 7 into bit 0) and exclusive-or the byte in.

| Machine | Address | Where |
|---|---|---|
| C64 | `$03e8`-`$03fb` | the end of the cassette buffer |
| C128 | `$0ba8`-`$0bbb` | the end of the cassette buffer |
| Commander X16 | `$07e0`-`$07f3` | the end of golden RAM |

On the C64 and C128 the socket library's record of open sockets is at the
start of the same buffer (13 bytes); the two do not touch.

A game that supports Vapor:

- looks there before it uses that memory for anything, at its start;
- if the signature, version and check byte are right, copies the record
  and clears its first byte, so that a ticket is never found twice;
- from then on may use the memory as it likes, **or** keeps it for the
  record (next).

No record means the game was started by hand.

**Keeping the record up to date** (recommended for a game that can leave
those 20 bytes alone).  Each time the server sends a new ticket (after
every login with one), the game writes the record again with it: the
first byte cleared, then the address and the ticket, the check byte, and
the first byte last, so that a half written record is never valid.  If the
game then crashes or is started again and the memory is still there, the
library finds a ticket that was never used and is back in its place
without the player doing anything.

Such a game clears the first byte when it is done with the room: when it
leaves, when the result is in and the player stops, and on every way out
it has.  A record left behind does little harm: the ticket is refused once
the place is gone (status 9), and the game goes on as if started by hand.

Whether the record outlives a reset depends on the machine.  On the C64 it
does not (the KERNAL clears pages 2 and 3 at a reset), so there this helps
after a crash into BASIC, RUN/STOP-RESTORE and `RUN`, not after the reset
button; the lobby client is the way back then.

## Services

`V` from a client names a service; the server's `V` goes to every member
that is ready or playing (the asker too) with the slot that asked, unless
noted.  A service the server does not have: `A`, status 8.

| Service | Request | The server's `V` |
|---|---|---|
| 1 dice | count (1), 1 to 16 | that many random bytes.  Nobody can know them before, the asker neither |
| 2 turn | slot (1), or `$ff` for the next member | the slot that has the turn now.  Only the member that has it may pass it (else `A`, status 1) |
| 3 timer | timer (1), 0 to 7; tenths of a second (2), 0 to stop it | when it runs out: the timer's number.  Setting a timer again replaces it.  The request itself is answered with `A` |
| 4 clock | none | to the asker only: milliseconds since `S` (4) |

Dice may be asked for by members that are ready; the others need a game
that has started.  When the member that has the turn leaves the room, the
turn goes to the next one, and everyone gets the `V`.

The seed of `S` is for a game whose members must make the same random
choices (the same pieces for everyone); the dice are for choices that no
member may know beforehand.

## Results

When a game is over, each playing member sends `O` with the result as it
saw it: for each slot a place (1 the winner; 0 did not finish) and a
score.  The server waits up to 10 seconds from the first for the others.
If all that came are the same, the result is agreed and counts for the
score table; if not, it is kept as disputed and does not.  Everyone gets
the server's `O`, and the room is as before the game.  Members that are
gone are not waited for.

An `O` in the lobby, with one entry, gives a score for the hello's game:
for a game played alone.  The server cannot check it.  A game's table can
be closed to such scores, or to guests.

## Files

A game is registered with a build for each machine and network interface,
and the server may have the files of a build: one, the program, or more,
the program first.  A game's entry in the list says whether (flag 1), how
many files, how large they are together, and the build's version, so a
client can say how long a download will take, and whether what it once
downloaded is still what the server has.  (The version is the CRC of the
files' CRCs; a client keeps it with the files and compares.)

`F` sends one file of the build for the asking client's machine and
interface.  Its `F` record has the size, the CRC and the name to save it
under: the game's name for the program, which is what is loaded, and the
file's own for the others.  Blocks are base records unless the client's
hello allowed longer ones.  The client checks the CRC (polynomial $1021,
start 0) over the whole file, and puts the file in its place only then.

While a file is sent the client sends nothing; the server takes the bytes
that leave as a sign of life.

## Updating a client program

A server can have newer builds of a client program, the Vapor Client
above all, registered like a game's with the program's name and a version
(`"client": true, "version": "0.3"` in `games.json`).  Such an entry is
no game: it is in no list and has no rooms.

The client's hello names the program and its version, `vapor 0.2`: the
last word is the version, numbers with dots between them, and what is
before it the name.  When the server has a build of that program for the
client's machine and interface whose version is higher, its hello says so:

| Update | |
|---|---|
| 0 | nothing newer here |
| 1 | a newer build can be downloaded |
| 2 | and this one is too old for this server (older than the entry's `"least"`): until it has logged in again as a newer one, every request but `F`, `I` and `Z` is answered with status 10 |

Files: how many the newer build is.  The client downloads them with `F`,
under the program's name, as it does a game's (number 0 is the program),
puts them in its own place and starts the new program.  The Vapor Client
keeps the program it was as `vapor.old`, so that a build that does not
work is not the end of it.

Versions are compared number by number: 0.10 is newer than 0.9.

**What stays as it is.**  A client that is too old for everything else
must still be able to fetch its replacement, from any later server.  So
this much of the protocol is not changed in a way that an older client
cannot follow, whatever else changes, also in a later version of the
protocol: the records' form (type, length, payload); the client's `H` as
far as the interface, and the server's `H` as far as update and files;
`L` with methods 0 and 1, and its answers `K` (kind 0) and `L`; `F` with
its answers `F`, `B` and `A`; `E`, `I` and `Z`.  A server that no longer
speaks a client's version of the protocol answers its hello all the same,
with update 2, and serves it that much.

## Idle time

The server's hello gives an idle time (15 seconds).  When the server has
heard nothing from a client for that long it sends `I`, ask; after four
such times of silence (a minute) it closes the connection.  A client must
therefore read, and answer, at least every few seconds, in a game too.
A client may ask as well, to see that the server is there or to measure
the way.  A client should: a server that vanishes without a word (a
network that drops, a machine switched off) is otherwise only noticed at
the next thing the client sends.

## What a client must have

| | Built into a game (core) | The lobby client (full) |
|---|---|---|
| Sends | `H`, `L` (method 2, perhaps 1), `Y`, `D`, `I`, `Z`; `V`, `O`, `X` as the game needs | everything |
| Reads | `H`, `L`, `K`, `J`, `W`, `S`, `D`, `I`, `E`; `V`, `O` as the game needs; skips the rest | everything |

## An example

A quick match from the lobby client, handed over to the game (payloads in
words):

```
client                              server
H  version 1, PETSCII, C64, class 4, 255, chat, 40x25, "", "vapor 0.1"
                                    H  version 1, 255, 15 s, "vapord"
L  method 1, device id, secret
                                    L  ok, claimed, "gillham"
Q  "nehtriz"
                                    J  room 7, slot 1, 2 players, starts by itself, "nehtriz", "otter", ""
                                    W  slot 0, in the room, host, "otter"
                                    W  slot 1, in the room, -, "gillham"
                                    A  Q, ok
K
                                    K  ticket, 300 s, 203.0.113.5, 8665
                                    A  K, ok
Z
        (writes the handoff record, loads the game; the others see
         W slot 1, loading)

H  version 1, PETSCII, C64, class 4, 255, -, 40x25, "nehtriz", "nehtriz 1.0"
                                    H  version 1, 255, 15 s, "vapord"
L  method 2, ticket
                                    L  ok, claimed, "gillham"
                                    K  ticket, 120 s, 203.0.113.5, 8665
                                    J  room 7, slot 1, ...
                                    W  slot 0, ready, host, "otter"
                                    W  slot 1, in the room, -, "gillham"
Y  1
                                    W  slot 1, ready, -, "gillham"
                                    A  Y, ok
                                    S  seed, 2 players, first slot 0
D  $ff, (two lines of garbage)
                                    D  slot 0, (a move of otter's)
O  2 entries: slot 0 place 1, slot 1 place 2
                                    O  agreed, the same
```

## Not in this version

Friends and invitations, a store of small files for each game and player,
achievements, watching a game, moderation (kick, mute), the challenge and
response login, a game's own code on the server.  Record types and
service numbers are free for them.

## Open points

- **The handoff addresses.**  The C64's (`$03e8`) and the X16's (`$07e0`)
  have each carried a ticket from one program to the next on a machine (a
  C64 Ultimate with JiffyDOS and an emulated 1581; an X16 loading from the
  SD card).  Not tried: other fast loaders and cartridges on the C64, and
  the C128's address at all.
- **The handoff record after a reset.**  On the C64 it is lost (the
  KERNAL clears the cassette buffer).  On the X16 it was still there after
  a hard reset through the Calypso, seen once; on the C128 it is not
  known.  And the place of a `gone` member is kept for 120 seconds, which
  is less than a game takes to load from a 1541: a game or a room may need
  to say how long.
- **The link classes' numbers** are a guess at useful steps; the ones for
  hardware come from the socket library's measurements.
- **The times** (idle 15 s, loading 300 s, gone 120 s, results 10 s) want
  trying with real links and a 1541.
- **How a result is agreed** is the simplest rule that works for two
  honest clients.  What a game with more players, or a member that lies,
  needs is open.
- **The server's address in a ticket** is one the server is told when it
  is started (it cannot see its own public address behind a router).
