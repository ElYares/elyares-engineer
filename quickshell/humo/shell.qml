// Prueba de humo del frontend nuevo (v4): una pastilla que se abre con un resorte, con el tema de Omarchy.
// Se corre con `qs -p quickshell/humo` y no toca la isla de Python que está corriendo.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

PanelWindow {
    id: win

    // El mismo nombre de capa que la isla de hoy: la regla de Hyprland (blur) ya lo conoce.
    WlrLayershell.namespace: "elyares"
    WlrLayershell.layer: WlrLayer.Top
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; left: true }
    margins { top: 40; left: 300 }
    implicitWidth: 640
    implicitHeight: 420
    color: "transparent"

    // Solo la pastilla recibe el ratón; el resto de la ventana deja pasar los clics.
    mask: Region { item: pill }

    // ── el tema de Omarchy: se relee solo cuando cambia ─────────────────────
    property color bg: "#161a20"
    property color accent: "#cbb693"
    property color fg: "#c2c7cf"
    FileView {
        path: Quickshell.env("HOME") + "/.config/omarchy/current/theme/colors.toml"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const pick = (key, fallback) => {
                const m = new RegExp("^" + key + "\\s*=\\s*\"(#[0-9a-fA-F]{6})\"", "m").exec(text())
                return m ? m[1] : fallback
            }
            win.bg = pick("background", "#161a20")
            win.accent = pick("accent", "#cbb693")
            win.fg = pick("foreground", "#c2c7cf")
        }
    }

    // ── abrir con una pausa del ratón (120 ms) y cerrar tras 400 ms ──────────
    property bool open: false
    Timer { id: openT; interval: 120; onTriggered: win.open = true }
    Timer { id: closeT; interval: 400; onTriggered: win.open = false }

    Rectangle {
        id: pill
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: win.open ? 560 : 150
        height: win.open ? 300 : 36
        radius: 26
        color: Qt.rgba(win.bg.r, win.bg.g, win.bg.b, 0.5)       // vidrio: Hyprland desenfoca lo de atrás
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.16)

        // Un resorte para abrir (con rebote) y otro, sin rebote, para cerrar. Quieto, no gasta cuadros.
        Behavior on width {
            SpringAnimation { spring: win.open ? 4.2 : 7; damping: win.open ? 0.26 : 1.0; epsilon: 0.25 }
        }
        Behavior on height {
            SpringAnimation { spring: win.open ? 4.2 : 7; damping: win.open ? 0.26 : 1.0; epsilon: 0.25 }
        }

        HoverHandler {
            onHoveredChanged: {
                if (hovered) { closeT.stop(); openT.start() } else { openT.stop(); closeT.start() }
            }
        }

        Rectangle {                                  // la «mascota» de prueba
            x: 12; y: 6; width: 24; height: 24; radius: 12
            color: win.accent
        }
        Text {
            x: 46; y: 8
            text: "elyares · humo (Quickshell)"
            color: win.fg
            font.pixelSize: 14
            opacity: pill.width > 300 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }
    }
}
