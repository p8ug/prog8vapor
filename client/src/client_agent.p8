;
; The Vapor Client's hook for a control agent: nothing, in a build for
; players.  A test build puts a module of this name before this one, which
; lets a test type keys and read the screen (vapord's p8/test/agent).
;
client_agent {
    %option ignore_unused

    sub start(bool net_ready) {
    }

    sub stop() {
    }
}
