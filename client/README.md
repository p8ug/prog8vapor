# The Vapor Client

The program a player loads: `LOAD"VAPOR",8` and `RUN`.  It is the lobby:
it logs the player in, shows the games, makes a match, loads the game and
hands the place in the room over to it, and is loaded again when the game
ends.  It is the one program that knows which server to talk to; a game
knows only what the Vapor Client left for it.

(Names, here and in the other documents: **the Vapor Client** is this
program, **the Vapor API** is the library in `../src` that a game is
built with, and a **game** is a game.  All of them are clients of a Vapor
server in the protocol's sense, which is why the word alone is not used
for any one of them.)

## Building

```
p8lib install                    # in the repository's root: the libraries
make SERVER=vapor.example.org    # build/vaporc64.prg, build/vaporcx16.prg, build/vaporm65.prg
make disk                        # build/vapor.d64, build/x16/VAPOR, build/vapor65.d81
```

`SERVER` and `PORT` (8665) are the server the program connects to when
the disk has no `vapor.conf` that names another (see below).

The X16 program is one file for both of its network cards.  It is built
on the socket library's Calypso driver, which loads the network code into
a RAM bank when the program starts: the Calypso's own `NET.BIN`, or
`NETZI.BIN`, the same calls for the ZiModem serial / WiFi card.  An X16
with only the ZiModem card needs `NETZI.BIN` in the SD card's root
directory (built in the
[socket library](https://github.com/p8ug/prog8socket), `docs/netzi.md`).
One with both cards uses the Calypso unless `NET.CFG` in the root
directory names `NETZI.BIN`; that file is the machine owner's choice for
every program.

The MEGA65 program uses the machine's own Ethernet, with mega-ip as the
TCP/IP stack: the socket library's `ETHML.BIN` has to be in the SD card's
root directory, in capitals (built in the socket library, `docs/mega65.md`).
The program itself is on a D81 image, which has no directories: the
games it downloads are side by side with it.  The address comes from
DHCP.  It is 80 columns wide, and its clock is the picture's frames: on
a PAL machine its waits are a fifth longer than the seconds it names.

## What it does

`src/vlobby.p8` is the program, on `vapor_lobby` and
[uilib](https://github.com/p8ug/prog8uilib)'s widgets that stay on the
screen: a list, a log, and a line for chat and commands (`/name x`).  On a
screen of 40 columns the list is above, six lines of it, and the log below
with the whole width; on a wider one they are side by side.

The screen is black while it runs (the colours it found are put back
when it ends or starts a game), with a bar at the top: the program and
its version, the player's name, and a square that is green when the
server is there and red when it is not.  The log's lines have colours by
what they are: a notice of the server's yellow, a line of chat with its
name in cyan (`<name> text`), something that went wrong pink (`! ...`),
a detail of the line above it grey.  The keys' names in the two lines at
the bottom are cyan.

The list is a menu, and everything but typing can be done with it:

- **The games** this machine and its network interface have a build of.
  Return on one opens its page.
- **A game's page**: what the game is, in the log (its title, the numbers
  of players, how many are there now, and the text the game was registered
  with), and what to do: *play* (a quick match: any open room, or a new
  one), *play offline* (where the game is one without the network too),
  *download* or *update* (see below), *rooms* (the open ones, to join
  one), *new room*, *scores*, *back*.
- **A room**: *start the game*, *play offline*, *leave the room*, and its
  members with their states.  The game is not started before the room has
  the players it needs: the first item says *start (needs a player)*
  until then, and the wait is here, where one can talk, not in the game.
  Starting loads the game (the file of the game's name) and hands the
  place over to it; when the game ends, its restart record loads `vapor`
  again, which logs in with the ticket the game left and is in the room
  again.  *Play offline* leaves the room and the server and loads the
  game without a ticket; it comes back here too when it ends.

Cursor up and down move, Return chooses, cursor left (or STOP) is a step
back.  A joystick does the same: up and down, fire or right to choose,
left for back.  It is the one in port 2 on the C64 and the first
controller on the X16 (not the keyboard's).  Tab goes on to the log and
the line; F5 and F7 in a room start the game and leave.

**Downloads.**  Where the server has the files of a game's build for this
machine and interface, the game's page offers *download*; where the disk
got them from the server before and the server now has another version,
*update*.  Each file comes into `vapor.tmp` first, and is put under its
own name only when all of it came and its CRC is right (renamed, or
copied where the drive cannot rename: the X16's card behind a Calypso), so
a download that breaks leaves the game on the disk as it was.  Which
versions the disk got is kept in `vapor.idx`.  The program does nothing
else while a file comes.

**Where the games are.**  On a drive with directories (the X16's card,
a C64 Ultimate's SoftIEC drive) each game has a directory of its own:

```
vapor  vapor.conf  vapor.old        the root: this program and what is its own
vpr/vapor.idx                       the versions that were downloaded
vpr/snowfire/snowfire  ...          a game's files, and what the game writes
```

The program makes `vpr` at its start, and a game's directory at its
download.  It works in the root and changes into a directory only while
it needs a file there, one level with each command (`cd:vpr`,
`cd:snowfire`, and `cd//` back, and `cd:/` for x16emu's host file system): that is what both drives take.  A game
is started from inside its directory, so it finds its files by their bare
names, and two games may each have a file of the same name.  The restart
record names this program as `//:vapor`, the file in the root from any
directory; so it must be in the root.  On a drive without directories (a
1541) everything is side by side, as before 0.5.

Games that an older Vapor Client downloaded to the root are not moved:
their pages offer *download* again, and the files in the root can be
deleted.

**Updating itself.**  The program says hello as `vapor 0.9` (`version` in
`src/vlobby.p8`: the number goes up with every release).  A server that
has a newer Vapor Client for this machine and interface says so in its
hello, and the list of games then ends with *update vapor*.  That
downloads the new program as a game's files are downloaded, keeps the one
that runs as `vapor.old`, and loads and starts the new one, which logs in
as the same player.  If a new build should not work, `vapor.old` is still
there to be loaded by hand.  A server may also say that this program is
too old for it: then the update starts by itself after the login (once: if
the new one is told the same, it says so and waits).

(`docs/PROTOCOL.md`, "Updating a client program", and the server's
README for how one is registered.)

**`vapor.conf`** is what the program keeps on the disk, beside itself: a
text file of lines `name=value` (a SEQ file on a Commodore drive), which
it writes at its first start and which a player may edit, on the machine
or on a PC: upper or lower case, PETSCII or ASCII, lines that end with a
return or a line feed.

```
server=vapor.example.org:8665
key=0123456789abcdef0123456789abcdef01234567
```

`server` is the server, with its port if that is not 8665; without the
line it is the one the program was built for (`make SERVER=...`), which
is also what the first start writes there.  So a program that a server
hands out as an update goes on talking to the server the disk names.
`key` is the device's id and secret, as the server gave them: with it
the program is the same player at every start.  A line it does not know
is not kept when it writes the file again.  A `vapor.key` from an older
Vapor Client is taken into the file once, and deleted.

It stays running whatever the connection does.  Without one it tries
again by itself, after 2 seconds and then after twice as long each time
up to a minute, and F1 tries at once; a connection that breaks puts it
back there (but not when the same player logged in somewhere else: then
only F1 connects).  A game whose file is not on the disk is said so, not
loaded.  It ends only when STOP, or F7 outside a room, is pressed twice, on the list or the log.

The program owns the loop: `uilib.pollkey()` gives a key or nothing, and
between keys it takes up to four records from `vapor.poll()`.

At its first start it is a guest, and keeps the device's credentials in
`vapor.conf` on the disk it was loaded from; from then on it is
that player.  `/pair` shows a pairing code for the server's web page
(port 8680), where the player claims the device under a name and a
password.

It lists eight games and six rooms at most, and no private rooms.  A
message box would stop the network while it is up, so it has none.  On
the C64 it is 26 KB.

It is built with `p8c` only (uilib uses modules that `prog8c` lacks), and
with `src/uilib_features.p8`: keys from the KERNAL, so that a test's
control agent can type them.  `src/socket_features.p8` trims the socket
library: no UDP, no long reads.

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
| `file(game, number)` | Download a file of the game's build (0: the program): a `T_FILE` record (`file_head()` gives `filesize`, `crc`, `name` to save it under), `T_BLOCK` records with its bytes, then the answer.  `game()` gives `files` and `version` of the build |
| `about(width, game)` | What a game is: `T_ABOUT` records, a line of text each, wrapped to `width`.  `about_line()` gives `text` |
| `scores(first, count, around, game)` | A score table: `T_SCORE` records.  `score()` gives `rank`, `points`, `name` |
| `create(flags, players, game, room)`, `join(id, code)`, `quick(game)` | Into a room: `T_JOINED`, the members, then the answer.  `joined()` gives `name` (the game), `title` (the room), `text` (a private room's code) |
| `start()` | The host starts the game |
| `rename(name)` | The player's name: `T_LOGIN` with it, then the answer (status 4 taken, 5 not a name) |
| `pair()` | Ask for a pairing code, to claim the device on the server's web page: `T_PAIR`, then the answer (status 1: claimed already).  `pair_code()` gives `text` (the code) and `seconds`.  When the player has typed it there, a `T_LOGIN` comes with the name, and `vapor.login_flags` has 1 |
| `say(channel, player, line)` | Chat to `LOBBY`, `ROOM` or a `PLAYER`.  `message()` takes a `T_MESSAGE` apart: `channel`, `name`, `text`.  Set `vapor.hello_flags` to 1 before connecting |
| `start_offline(program, launcher) -> bool` | Load a game to be played without the network: out of the room and off the server, no handoff record, a restart record that names `launcher`.  Returns only when that failed |
| `start_game(program, launcher) -> bool` | Hand the place over and load the game: a ticket into the handoff record, bye, a restart record that names `launcher` (this program), and `program` is loaded.  Returns only when that failed |
| `back(client) -> bool` | At the lobby client's start: log in with the ticket a game left.  False with `NO_TICKET`: started by hand |

`vapor.update` and `vapor.update_files` are what the server's hello said
of this program: `UPDATE_THERE` or `UPDATE_NEEDED` when it has a newer
one, and how many files that is.
