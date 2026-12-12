# The first drawing, a valley at noon, so a new window shows each kind
# of shape. It is no step of the history and no change of the document.
namespace eval vector::sample {}

proc vector::sample::draw {c} {
    set shapes {
        rect {40 40 600 400} {fill #e0f2fe stroke "" width 0 opacity 100} {}
        ellipse {450 70 550 170} {fill #fbbf24 stroke #f59e0b width 3 opacity 100} {}
        polygon {40 400 200 190 320 330 420 230 600 400} {fill #34d399 stroke #047857 width 2 opacity 100} {}
        rect {90 300 170 360} {fill #f87171 stroke #7f1d1d width 2 opacity 100} {}
        free {70 120 100 100 130 112 160 96 190 110} {fill "" stroke #1e293b width 3 opacity 100} {}
        line {230 110 330 80} {fill "" stroke #2563eb width 4 opacity 100} {}
        text {60 52} {fill #0f172a stroke "" width 0 opacity 100} "Valley at noon"
    }
    set ids [lmap {tool xy style text} $shapes { vector::doc::add $c $tool $xy $style $text }]
    # The red square is turned, with the transform of the canvas.
    $c transform [lindex $ids 3] rotate -12 130 330
    $c history clear
    $c changes get
    ztk::canvas selection $c set [lindex $ids 1]
}
