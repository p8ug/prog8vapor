;
; The Vapor Client on the MEGA65: what differs from the other machines.
;
%import textio

client_platform {
    %option ignore_unused

    sub joystick() -> ubyte {
        ; -- the joystick in port 2: 1 up, 2 down, 4 left, 8 right, 16 fire
        return (@($dc00) ^ $ff) & $1f
    }

    ; The screen's colours: black, border too, while the program runs, and
    ; what they were before when it ends or starts a game.
    ubyte was_border
    ubyte was_background
    sub colors(bool on) {
        if on {
            was_border = c64.EXTCOL
            was_background = c64.BGCOL0
            c64.EXTCOL = 0
            c64.BGCOL0 = 0
        } else {
            c64.EXTCOL = was_border
            c64.BGCOL0 = was_background
        }
    }

    sub cell(ubyte col, ubyte row) -> ubyte {
        ; -- the screen code at a place
        return txt.getchr(col, row)
    }

    sub ink(ubyte col, ubyte row, ubyte count, ubyte color) {
        ; -- another colour for count cells of a row; what they show stays
        while count != 0 {
            txt.setclr(col, row, color)
            col++
            count--
        }
    }

    sub unstop() {
        ; -- at the end: until the STOP key is let go
        while cbm.STOP2() {
        }
    }

    sub forget() {
        ; -- at the end: the program out of BASIC's memory (the link of
        ;    its one line), so that a second RUN finds nothing
        @($2001) = 0
        @($2002) = 0
    }

    ; vapor.conf is a text file, and so a SEQ file
    str conf_read = "vapor.conf,s,r"
    str conf_write = "vapor.conf,s,w"
}
