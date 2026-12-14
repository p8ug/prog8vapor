;
; The network interface this build is for: a ZiModem card at IO4 ($9F80).
; Its id goes into the hello, so that the server offers the games that
; have a build for it (docs/PROTOCOL.md, "Network interfaces").
;
vapor_interface {
    %option ignore_unused

    ; "ZIMD1", as ASCII codes: a text in quotes would be in the machine's own
    ubyte[5] id = [$5a, $49, $4d, $44, $31]
}
