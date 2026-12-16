;
; The network interface this build is for: the Calypso's network calls
; (NET.BIN, or NETZI.BIN for the ZiModem card).
; Its id goes into the hello, so that the server offers the games that
; have a build for it (docs/PROTOCOL.md, "Network interfaces").
;
; A build for another interface has a module of this name of its own,
; beside the socket_platform.p8 that picks the driver, in a directory that
; comes before the library's in -srcdirs.
;
vapor_interface {
    %option ignore_unused

    ; "CALY1", as ASCII codes: a text in quotes would be in the machine's own
    ubyte[5] id = [$43, $41, $4c, $59, $31]
}
