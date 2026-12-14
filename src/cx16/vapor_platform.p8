;
; vapor on the Commander X16 (the Calypso, or ZiModem with the program's
; own socket_platform.p8)
;
%import syslib

vapor_platform {
    %option ignore_unused

    const ubyte MACHINE = 3
    const ubyte LINK = 4            ; ZiModem at 230400 baud is the least
    const uword HANDOFF = $07e0     ; the end of golden RAM, 20 bytes

    sub handoff() -> ^^ubyte {
        return HANDOFF
    }

    sub ticks() -> uword {
        ; -- the jiffy clock, 1/60 s
        return cbm.RDTIM16()
    }

    sub pause() {
        ; -- between two reads that brought nothing
    }

    sub columns() -> ubyte {
        cx16.r0L, cx16.r1L = cbm.SCREEN()
        return cx16.r0L
    }

    sub rows() -> ubyte {
        cx16.r0L, cx16.r1L = cbm.SCREEN()
        return cx16.r1L
    }
}
