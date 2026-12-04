// La mascota, sencilla: un cuerpo, dos ojos y una antena cuyo color dice el gesto.
// Nada se anima en reposo (`pet: "idle"`): así la isla callada cuesta 0 % de CPU.
import QtQuick

Item {
    id: root
    property string pet: "idle"            // idle | working | permission | waiting | done | confused | annoyed
    property color body: "#cbb693"         // el color del personaje
    property color ink: "#161a20"          // los ojos
    property color signal: "#cbb693"       // la antena: verde, rojo o ámbar según el gesto
    property bool motion: true
    property string role: "engineer"       // qué gorra lleva
    readonly property color hat: Qt.darker(body, 1.5)

    // Con `sprites` (la carpeta que el daemon llena con los monos de la v2) se muestra el personaje de verdad; sin ella,
    // el dibujo sencillo de abajo.
    property string sprites: ""
    readonly property string frame: pet === "working" || pet === "permission" || pet === "done" ? pet : "idle"

    implicitWidth: 26; implicitHeight: sprites ? 30 : 26

    readonly property bool lively: motion && pet !== "idle"

    Image {
        visible: root.sprites !== ""
        anchors.fill: parent
        y: root.lively && root.pet === "working" && figure.beat ? -1.5 : 0
        source: root.sprites ? "file://" + root.sprites + "/" + root.role + "-" + root.frame + "-28.png" : ""
        fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true; asynchronous: true
    }

    Item {
        id: figure
        visible: root.sprites === ""
        anchors.fill: parent
        // Nada se anima cuadro a cuadro: un cuadro por cada pulso (2 Hz) cuesta una fracción de lo que costaría
        // una animación suave, y la isla está siempre a la vista. Trabajar la hace saltar; un permiso, parpadear más rápido.
        property bool beat: false
        y: root.lively && root.pet === "working" && beat ? -1.5 : 0
        Timer {
            interval: root.pet === "permission" ? 260 : 600; repeat: true; running: root.lively
            onTriggered: figure.beat = !figure.beat
            onRunningChanged: if (!running) figure.beat = false
        }

        Rectangle {                          // la antena
            x: 12; y: 1; width: 2; height: 5; color: root.body
        }
        Rectangle {
            id: bulb
            x: 10.5; y: 0; width: 5; height: 5; radius: 2.5
            color: root.signal
            opacity: root.lively && figure.beat ? 0.35 : 1
        }
        Rectangle {                          // el cuerpo
            x: 2; y: 6; width: 22; height: 18; radius: 7
            color: root.body
            Rectangle {                      // ojo izquierdo
                id: eyeL
                x: 5; y: root.pet === "waiting" ? 7 : 5
                width: 4; height: eyes.h; radius: root.pet === "done" ? 2 : 1.5
                color: root.ink
            }
            Rectangle {                      // ojo derecho
                x: 13; y: eyeL.y; width: 4; height: eyes.h; radius: eyeL.radius
                color: root.ink
            }
            QtObject {                       // «done» los pone contentos; «waiting», entornados
                id: eyes
                property real h: root.pet === "waiting" ? 2 : root.pet === "done" ? 3 : blink.closed ? 1 : 6
            }
            Rectangle {                      // la boca, solo cuando acaba
                visible: root.pet === "done"
                x: 8; y: 12; width: 6; height: 2; radius: 1; color: root.ink
            }
        }

        // la gorra de cada personaje, en pocas formas (la de GTK tiene más detalle)
        Item {
            id: hatLayer
            x: 2; y: 3; width: 22; height: 8
            Rectangle { visible: root.role === "engineer" || root.role === "auditor"          // gorra: casco y visera
                        x: 3; y: 1; width: 16; height: 5; radius: 3; color: root.hat }
            Rectangle { visible: root.role === "engineer"; x: 3; y: 5; width: 20; height: 2; radius: 1; color: root.hat }
            Rectangle { visible: root.role === "auditor"; x: -1; y: 5; width: 10; height: 2; radius: 1; color: root.hat }
            Rectangle { visible: root.role === "architect"; x: 3; y: 0; width: 16; height: 7; radius: 7; color: root.hat }   // casco
            Rectangle { visible: root.role === "architect"; x: 1; y: 5; width: 20; height: 2; radius: 1; color: root.hat }
            Rectangle { visible: root.role === "reviewer"; x: 1; y: 4; width: 20; height: 3; radius: 1; color: root.hat }    // visera de lado a lado
            Rectangle { visible: root.role === "designer"; x: 2; y: 1; width: 18; height: 6; radius: 6; rotation: -10; color: root.hat }   // boina
            Rectangle { visible: root.role === "mobile"; x: 2; y: 0; width: 18; height: 8; radius: 7; color: root.hat }     // gorro
            Rectangle { visible: root.role === "mobile"; x: 1; y: 5; width: 20; height: 3; radius: 1; color: Qt.lighter(root.hat, 1.3) }
            Rectangle { visible: root.role === "devops"; x: 0; y: 1; width: 22; height: 8; radius: 8; color: root.hat }     // capucha
            Rectangle { visible: root.role === "researcher"; x: 4; y: 0; width: 14; height: 5; radius: 3; color: root.hat } // sombrero explorador
            Rectangle { visible: root.role === "researcher"; x: -1; y: 4; width: 24; height: 2; radius: 1; color: root.hat }
            Rectangle { visible: root.role === "coach"; x: 1; y: 1; width: 20; height: 4; radius: 4; color: "transparent"; border.width: 2; border.color: root.hat }   // diadema con auricular
            Rectangle { visible: root.role === "coach"; x: -1; y: 6; width: 3; height: 6; radius: 1.5; color: root.hat }
            Repeater {                                                                                                       // pelo revuelto
                model: root.role === "analyst" || root.role === "tester" ? 4 : 0
                Rectangle { x: 3 + index * 4.5; y: index % 2 ? 1 : 3; width: 4; height: 6; radius: 2; color: root.hat }
            }
            Rectangle { visible: root.role === "tester"; x: 2; y: 4; width: 18; height: 3; radius: 1.5; color: Qt.lighter(root.hat, 1.5) }   // gafas
        }
    }

    // parpadeo: solo mientras hay algo que hacer (un Timer en reposo despertaría el motor)
    QtObject { id: blink; property bool closed: false }
    Timer {
        interval: 3200; repeat: true; running: root.lively
        onTriggered: { blink.closed = true; unblink.start() }
    }
    Timer { id: unblink; interval: 120; onTriggered: blink.closed = false }
}
