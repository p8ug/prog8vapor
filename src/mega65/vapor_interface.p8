;
; The network interface this build is for: the MEGA65's Ethernet with
; mega-ip (the socket library's ETHML.BIN).  Its id goes into the hello,
; so that the server offers the games that have a build for it
; (docs/PROTOCOL.md, "Network interfaces").
;
vapor_interface {
    %option ignore_unused

    ; "M65E1", as ASCII codes: a text in quotes would be in the machine's own
    ubyte[5] id = [$4d, $36, $35, $45, $31]
}
