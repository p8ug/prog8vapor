;
; The socket library's switches for the programs here (in place of the
; library's own file, which this directory comes before).  Vapor is one
; TCP connection of small records: no UDP, no reads of more than a block,
; and on the X16's ZiModem card one connection where the library has room
; for four (512 bytes of buffer for each; a test build with a control
; agent has a file of its own, with two).  The card's address comes from make (ZIBASE), so that
; the driver need not look for it.
;
%import client_config

socket_features {
    %option ignore_unused

    const bool TRACK_SOCKETS = true
    const bool BIG_READS = false
    const bool UDP = false
    const ubyte ZIMODEM_SPEED = 1       ; 230400 baud
    const ubyte ZIMODEM_SOCKETS = 1     ; the Vapor Client's one connection
    const uword ZIMODEM_BASE = cfg.zimodem_base     ; make's ZIBASE: where the card is, or 0 to look for it
}
