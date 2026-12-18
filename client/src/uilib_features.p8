;
; uilib's feature switches for the lobby client (in place of uilib's own
; file, which this directory comes before): keys from the KERNAL, so that
; the control agent can type them (it sits on GETIN), and nothing in an
; REU.
;
uilib_features {
    %option ignore_unused

    const bool USE_XMEM = false
    const long XMEM_SAVE_SIZE = 16384
    const bool USE_KEYBOARD = false
    const bool USE_SHORTCUTS = false
    const bool USE_CLIPBOARD = false
    const ubyte CLIPBOARD_SIZE = 64
    const bool USE_LINE_ENDS = false
    const bool USE_CHARSET = false
    const bool CHARSET_OSCII = false
    const ubyte EDIT_TAB_WIDTH = 4
    const bool USE_EDIT_SELECT = false
    const bool USE_MOUSE = false
    const bool USE_IDLE = false
    ; No menus, dialogs or message boxes here (they would stop the network
    ; while they are up), so nothing of the screen is ever kept: uilib's 4 KB
    ; for that on the X16, 2 KB on the C64, and a dialog's undo are not
    ; needed.  The line that is typed is 61 bytes with its 0: STOP puts it
    ; back as it was.
    const uword SAVE_SIZE = 1
    const uword INPUT_UNDO_SIZE = 61
    const uword DIALOG_UNDO_SIZE = 1
    const uword FILES_BUFFER_SIZE = 768
    const ubyte FILES_MAX = 48
}
