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
}
