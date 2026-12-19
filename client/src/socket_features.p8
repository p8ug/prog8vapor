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
    ; the MEGA65: an address from DHCP, the server by its name, no listening
    const long MEGAIP_ADDRESS = 0
    const long MEGAIP_GATEWAY = 0
    const long MEGAIP_NETMASK = $ffffff00
    const bool MEGAIP_DNS = true
    const long MEGAIP_DNS_SERVER = 0
    const bool MEGAIP_LISTEN = false
}
