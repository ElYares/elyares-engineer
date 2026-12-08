// Los paneles de la isla abierta: Pomodoro, Spotify, Consumo y Git. Solo dibuja lo que el daemon manda
// en `snap.panels`; lo único que hace es pedir los botones de Spotify.
import QtQuick

Item {
    id: root
    property bool tech: false                 // «Modo técnico»: esquinas rectas, bordes de 1 px y letra monoespaciada
    readonly property string fam: tech ? "JetBrainsMono Nerd Font" : ""
    function sq(r) { return tech ? 0 : r }
    property string which: "pomodoro"       // pomodoro | spotify | usage | git
    property var info: ({})                 // snap.panels
    property color fg: "#c2c7cf"
    property color accent: "#cbb693"
    property color ok: "#35d07f"            // los colores de aviso: los pasa la isla (más oscuros sobre un fondo claro)
    property color err: "#ff4d5e"
    property color warn: "#ffd23f"
    property color hot: "#ff9f43"
    signal spotifyAction(string action)
    signal serverOpen(string alias)
    signal boxOrder(string name, string path)

    function mmss(s) { s = Math.max(0, Math.round(s)); return Math.floor(s / 60) + ":" + ("0" + (s % 60)).slice(-2) }
    function barColor(pct) { return pct >= 90 ? root.err : pct >= 70 ? root.hot : pct >= 50 ? root.warn : root.ok }

    component Bar: Rectangle {
        property real value: 0               // 0..1
        property color tone: root.accent
        height: 6; radius: 3; color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.12)
        Rectangle { width: parent.width * Math.max(0, Math.min(1, parent.value)); height: parent.height; radius: 3; color: parent.tone }
    }
    component Label: Text { font.family: root.fam; color: root.fg; font.pixelSize: 13; elide: Text.ElideRight }
    component Empty: Label { property bool shown: false; visible: shown; opacity: 0.6 }

    // ── Pomodoro ──────────────────────────────────────────────────────────
    Item {
        anchors.fill: parent; visible: root.which === "pomodoro"
        readonly property var st: root.info.pomodoro ? root.info.pomodoro.status : null
        readonly property var tasks: root.info.pomodoro ? root.info.pomodoro.tasks : []
        Empty { shown: !parent.st; text: "coffe no responde" }
        Column {
            visible: !!parent.st; width: parent.width; spacing: 6
            Row {
                spacing: 12
                Text { font.family: root.fam; text: parent.parent.parent.st ? parent.parent.parent.st.clock : ""; color: root.fg; font.pixelSize: 30; font.bold: true }
                Label { anchors.verticalCenter: parent.verticalCenter; width: 380
                        text: parent.parent.parent.st ? parent.parent.parent.st.text + (parent.parent.parent.st.task ? "  ·  " + parent.parent.parent.st.task : "") : "" }
            }
            Bar { width: parent.width; value: parent.parent.st ? parent.parent.st.progress : 0 }
            Label { opacity: 0.7; font.pixelSize: 12
                    text: parent.parent.st ? "hoy " + parent.parent.st.today + " 🍅  ·  ciclo " + parent.parent.st.cycle + "/" + parent.parent.st.cycle_of : "" }
            Repeater {
                model: parent.parent.tasks.slice(0, 3)
                delegate: Label { width: root.width; opacity: 0.8; font.pixelSize: 12; text: "· " + modelData.title }
            }
        }
    }

    // ── Spotify ───────────────────────────────────────────────────────────
    Item {
        anchors.fill: parent; visible: root.which === "spotify"
        readonly property var sp: root.info.spotify
        Empty { shown: !parent.sp; text: "Spotify está cerrado" }
        Column {
            visible: !!parent.sp; width: parent.width; spacing: 6
            Label { width: root.width; font.pixelSize: 16; font.bold: true; text: parent.parent.sp ? parent.parent.sp.title : "" }
            Label { width: root.width; opacity: 0.7; text: parent.parent.sp ? parent.parent.sp.artist + "  ·  " + parent.parent.sp.album : "" }
            Bar { width: parent.width; value: parent.parent.sp && parent.parent.sp.length ? parent.parent.sp.position / parent.parent.sp.length : 0 }
            Label { opacity: 0.6; font.pixelSize: 12
                    text: parent.parent.sp ? root.mmss(parent.parent.sp.position) + " / " + root.mmss(parent.parent.sp.length) : "" }
            Row {
                spacing: 10
                Repeater {
                    model: [{ a: "prev", t: "⏮" }, { a: "play", t: "⏯" }, { a: "next", t: "⏭" }]
                    delegate: Rectangle {
                        width: 44; height: 28; radius: root.sq(14); color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.10)
                        Text { font.family: root.fam; anchors.centerIn: parent; text: modelData.t; color: root.fg; font.pixelSize: 15 }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.spotifyAction(modelData.a) }
                    }
                }
            }
        }
    }

    // ── Consumo de Claude ─────────────────────────────────────────────────
    Item {
        anchors.fill: parent; visible: root.which === "usage"
        readonly property var us: root.info.usage
        Empty { shown: !parent.us; text: "claudebar no responde" }
        Column {
            visible: !!parent.us; width: parent.width; spacing: 8
            Repeater {
                model: parent.parent.us ? [{ k: "session", n: "Sesión" }, { k: "weekly", n: "Semana" }].filter(w => parent.parent.us[w.k]) : []
                delegate: Column {
                    width: root.width; spacing: 3
                    readonly property var w: root.info.usage[modelData.k]
                    Label { width: parent.width; text: modelData.n + "  " + Math.round(parent.w.pct) + " %  ·  reinicia en " + parent.w.left }
                    Bar { width: parent.width; value: parent.w.pct / 100; tone: root.barColor(parent.w.pct) }
                }
            }
            Repeater {
                model: parent.parent.us ? parent.parent.us.models : []
                delegate: Label { width: root.width; opacity: 0.7; font.pixelSize: 12; text: modelData.name + "  " + Math.round(modelData.pct) + " %" }
            }
        }
    }

    // ── Contenedores ──────────────────────────────────────────────────────
    Item {
        id: cont
        anchors.fill: parent; visible: root.which === "containers"
        readonly property var ct: root.info.containers
        Empty { shown: !parent.ct; text: "docker no responde" }
        Label { visible: !!parent.ct; width: root.width; font.bold: true
                text: parent.ct ? parent.ct.totals.up + " de " + parent.ct.totals.total + " arriba  ·  CPU " + Math.round(parent.ct.totals.cpu) + " %" : "" }
        Flickable {
            visible: !!parent.ct; y: 22; width: parent.width; height: parent.height - 22
            contentHeight: boxes.height; clip: true; boundsBehavior: Flickable.StopAtBounds
            Column {
                id: boxes; width: parent.width; spacing: 4
                Repeater {
                    model: cont.ct ? cont.ct.projects : []
                    delegate: Item {
                        width: boxes.width; height: 26
                        readonly property bool up: modelData.running > 0
                        readonly property bool busy: !!modelData.busy
                        Text { font.family: root.fam; id: dot; text: parent.up ? "●" : "○"; color: parent.up ? root.ok : root.fg
                               opacity: parent.up ? 1 : 0.5; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                        Label { x: 16; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 16 - act.width - 8
                                font.pixelSize: 12; opacity: parent.up || parent.busy ? 1 : 0.5
                                text: modelData.name + "  —  " + (parent.busy ? (modelData.note || (modelData.busy === "up" ? "Levantando…" : "Tumbando…"))
                                                  : parent.up ? "Arriba " + modelData.running + "/" + modelData.total + "  ·  " + modelData.mem : "Apagado") }
                        Rectangle {
                            id: act; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            width: 74; height: 22; radius: root.sq(11); opacity: parent.busy ? 0.4 : 1
                            color: parent.up ? Qt.rgba(root.hot.r, root.hot.g, root.hot.b, 0.22) : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.12)
                            border.width: root.tech ? 1 : 0; border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.22)
                            Text { anchors.centerIn: parent; font.family: root.fam; font.pixelSize: 11; color: root.fg
                                   text: parent.parent.busy ? "…" : parent.parent.up ? "Tumbar" : "Levantar" }
                            MouseArea { anchors.fill: parent; enabled: !parent.parent.busy; cursorShape: Qt.PointingHandCursor
                                        onClicked: root.boxOrder(parent.parent.up ? "box_stop" : "box_up", modelData.path) }
                        }
                    }
                }
            }
        }
    }

    // ── Servidores (solo los alias de ~/.ssh/config; un clic abre ssh en Ghostty) ──
    Item {
        anchors.fill: parent; visible: root.which === "servers"
        readonly property var sv: root.info.servers ? root.info.servers : []
        Empty { shown: !parent.sv.length; text: "no hay servidores en ~/.ssh/config" }
        Flow {
            width: parent.width; spacing: 8
            Repeater {
                model: parent.parent.sv
                delegate: Rectangle {
                    width: alias.width + 24; height: 28; radius: root.sq(14); color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.10)
                    Text { font.family: root.fam; id: alias; anchors.centerIn: parent; text: modelData; color: root.fg; font.pixelSize: 13 }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.serverOpen(modelData) }
                }
            }
        }
    }
}
