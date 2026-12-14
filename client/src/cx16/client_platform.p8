;
; The Vapor Client on the Commander X16: what differs from the other machines.
;
; The X16's main memory ends at $9f00, and the program with its buffers is
; larger than that with the ZiModem driver.  So the parts that run seldom,
; and work on the disk, are in an overlay: bank 1 of the X16's high memory
; (p8c's %overlay; docs/OVERLAYS.md there).  The program is two files then,
; the loader and vapor.non.  Nothing here is called while a game's records
; come in, and none of it hands an address in high memory on.  diskio is
; not among them: the Calypso's driver loads its net.bin into high memory
; with it, which code that is itself there cannot do.
;
%overlay 1, main.fetch, main.download, main.copy_file, main.exists, main.index_load, main.index_find, main.index_put, main.on_disk, main.login, main.layout, main.show_game, main.show_rooms, main.typed, main.offline

client_platform {
    %option ignore_unused

    sub joystick() -> ubyte {
        ; -- the first controller (not the keyboard's, which is the keys
        ;    again): 1 up, 2 down, 4 left, 8 right, 16 fire (B, A or start)
        bool absent
        cx16.r1, absent = cx16.joystick_get(1)
        if absent
            return 0
        ubyte low = lsb(cx16.r1) ^ $ff       ; a button that is down is a 0 there
        ubyte high = msb(cx16.r1) ^ $ff
        ubyte found = 0
        if low & %00001000 != 0
            found |= 1
        if low & %00000100 != 0
            found |= 2
        if low & %00000010 != 0
            found |= 4
        if low & %00000001 != 0
            found |= 8
        if low & %10010000 != 0 or high & %10000000 != 0
            found |= 16
        return found
    }
}
