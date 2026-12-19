;
; vapor on the MEGA65 (its Ethernet, with mega-ip: the socket library's
; ETHML.BIN on the SD card)
;
%import syslib
%import textio

vapor_platform {
    %option ignore_unused

    const ubyte MACHINE = 4
    const ubyte LINK = 5
    const uword HANDOFF = $1dc0     ; behind the restart record, below the socket library's stub: 20 bytes

    sub handoff() -> ^^ubyte {
        return HANDOFF
    }

    ; The KERNAL has no jiffy clock (RDTIM reads the time of day): the
    ; picture's frames are counted, from the VIC-IV's 8-bit count, which
    ; must be read at least every 255 frames.  50 a second in PAL, 60 in
    ; NTSC: the library's waits are a fifth longer on a PAL machine.
    uword tick_count
    ubyte tick_frame

    sub ticks() -> uword {
        ubyte frame = @($d7fa)
        tick_count += frame - tick_frame
        tick_frame = frame
        return tick_count
    }

    sub pause() {
        ; -- between two reads that brought nothing
    }

    sub columns() -> ubyte {
        return txt.width()
    }

    sub rows() -> ubyte {
        return txt.height()
    }
}
