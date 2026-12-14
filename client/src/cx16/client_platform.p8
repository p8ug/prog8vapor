;
; The Vapor Client on the Commander X16: what differs from the other machines.
;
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
