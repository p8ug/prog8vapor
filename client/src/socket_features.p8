;
; The socket library's switches for the programs here (in place of the
; library's own file, which this directory comes before).  Vapor is one
; TCP connection of small records, and a test build's control agent is a
; second: no UDP, no reads of more than a block, and on the X16's ZiModem
; card two connections where the library has room for four (512 bytes of
; buffer for each).  The card's address comes from make (ZIBASE), so that
; the driver need not look for it.
;
%import client_config

socket_features {
    %option ignore_unused

    const bool TRACK_SOCKETS = true
    const bool BIG_READS = false
    const bool UDP = false
    const ubyte ZIMODEM_SPEED = 1       ; 230400 baud
    const ubyte ZIMODEM_SOCKETS = 2     ; the game's or the lobby's, and the agent's
    const uword ZIMODEM_BASE = cfg.zimodem_base     ; make's ZIBASE: where the card is, or 0 to look for it
}
