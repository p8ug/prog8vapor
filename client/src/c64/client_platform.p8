;
; The Vapor Client on the C64: what differs from the other machines.
;
client_platform {
    %option ignore_unused

    sub joystick() -> ubyte {
        ; -- the joystick in port 2: 1 up, 2 down, 4 left, 8 right, 16 fire.
        ;    Between two scans of the keyboard the KERNAL leaves the port's
        ;    lines high, so a line that is low is the stick's.
        return (@($dc00) ^ $ff) & $1f
    }

    ; The screen's colours: black, border too, while the program runs, and
    ; what they were before when it ends or starts a game.
    ubyte was_border
    ubyte was_background
    ubyte was_ink
    sub colors(bool on) {
        if on {
            was_border = c64.EXTCOL
            was_background = c64.BGCOL0
            was_ink = cbm.COLOR
            c64.EXTCOL = 0
            c64.BGCOL0 = 0
        } else {
            c64.EXTCOL = was_border
            c64.BGCOL0 = was_background
            cbm.COLOR = was_ink
        }
    }

    sub cell(ubyte col, ubyte row) -> ubyte {
        ; -- the screen code at a place
        return @(cbm.Screen + (row as uword) * 40 + col)
    }

    sub ink(ubyte col, ubyte row, ubyte count, ubyte color) {
        ; -- another colour for count cells of a row; what they show stays
        uword at = cbm.Colors + (row as uword) * 40 + col
        while count != 0 {
            @(at) = color
            at++
            count--
        }
    }

    sub unstop() {
        ; -- at the end: until the STOP key is let go.  The key is asked
        ;    for in the KERNAL's own cell: Prog8 turns the STOP vector off
        ;    while a program runs, so STOP2 never sees it.
        while @($91) == $7f {
        }
        sys.wait(6)
        cbm.kbdbuf_clear()
    }

    sub forget() {
        ; -- at the end: the program out of BASIC's memory (the link of
        ;    its one line), so that a second RUN finds nothing
        @($0801) = 0
        @($0802) = 0
    }

    ; vapor.conf is a text file, and so a SEQ file: a drive takes a file
    ; that is opened as a program's (which diskio does) for one, unless
    ; the name says otherwise
    str conf_read = "vapor.conf,s,r"
    str conf_write = "vapor.conf,s,w"
}
