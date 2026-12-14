;
; vapor on the C64 (the Ultimate's UCI)
;
%import syslib

vapor_platform {
    %option ignore_unused

    const ubyte MACHINE = 1
    const ubyte LINK = 4            ; a C64 Ultimate at 1 MHz; 5 at 64 MHz
    const uword HANDOFF = $03e8     ; the end of the cassette buffer, 20 bytes

    sub handoff() -> ^^ubyte {
        return HANDOFF
    }

    sub ticks() -> uword {
        ; -- the jiffy clock, 1/60 s
        return cbm.RDTIM16()
    }

    sub pause() {
        ; -- between two reads that brought nothing: a read is slow enough
    }

    sub columns() -> ubyte {
        return 40
    }

    sub rows() -> ubyte {
        return 25
    }
}
