;
; The socket library's switches for the programs here (in place of the
; library's own file, which this directory comes before).  Vapor is one
; TCP connection of small records: no UDP, no reads of more than a block.
;

socket_features {
    %option ignore_unused

    const bool TRACK_SOCKETS = true
    const bool BIG_READS = false
    const bool UDP = false
}
