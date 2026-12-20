;
; The Vapor Client on the Commander X16: what differs from the other machines.
;
%import textio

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

    ; The screen's colours: a black background while the program runs, and
    ; the machine's own (white on blue) when it ends or starts a game.
    sub colors(bool on) {
        if on
            txt.color2(1, 0)
        else
            txt.color2(1, 6)
    }

    sub cell(ubyte col, ubyte row) -> ubyte {
        ; -- the screen code at a place
        return txt.getchr(col, row)
    }

    sub ink(ubyte col, ubyte row, ubyte count, ubyte color) {
        ; -- another colour for count cells of a row; what they show, and
        ;    their background, stay
        while count != 0 {
            txt.setclr(col, row, (txt.getclr(col, row) & $f0) | color)
            col++
            count--
        }
    }

    asmsub unstop() {
        ; -- at the end: the KERNAL's STOP flag stays set from the key
        ;    going down until another key comes, so waiting for it would
        ;    never end.  Another key is put into the keyboard's queue,
        ;    which clears the flag, and the queue is emptied.
        %asm {{
            lda  #$20
            jsr  $fec3              ; kbdbuf_put
-           jsr  $ffe4              ; GETIN
            bne  -
            rts
        }}
    }

    sub forget() {
        ; -- at the end: the program out of BASIC's memory (the link of
        ;    its one line), so that a second RUN finds nothing
        @($0801) = 0
        @($0802) = 0
    }

    ; vapor.conf, as it is opened to read and to write: the card's files
    ; have no types
    str conf_read = "vapor.conf"
    str conf_write = "vapor.conf"
}
