;
; The network interface this build is for: the Ultimate Command Interface.
; Its id goes into the hello, so that the server offers the games that
; have a build for it (docs/PROTOCOL.md, "Network interfaces").
;
; A build for another interface has a module of this name of its own,
; beside the socket_platform.p8 that picks the driver, in a directory that
; comes before the library's in -srcdirs.
;
vapor_interface {
    %option ignore_unused

    ; "UCI64", as ASCII codes: a text in quotes would be in the machine's own
    ubyte[5] id = [$55, $43, $49, $36, $34]
}
