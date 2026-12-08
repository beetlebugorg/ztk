# The sample trails: {name detail symbol climb}. The path of each trail
# on its map comes from its place in the list (path).
namespace eval trails {
    variable list {
        {"Ridge loop"       "6.2 km · 2 h 10 min" mountain.2    420}
        {"Harbor walk"      "3.1 km · 50 min"     water.waves   20}
        {"Cedar falls"      "8.4 km · 3 h"        tree          560}
        {"North pier run"   "5.0 km · 28 min"     figure.run    10}
        {"Old mill path"    "4.6 km · 1 h 30 min" leaf          140}
        {"Summit trail"     "11.8 km · 5 h"       mountain.2    980}
        {"Lakeside circuit" "7.3 km · 2 h"        water.waves   90}
        {"Fern gully"       "2.4 km · 45 min"     leaf          110}
        {"Coast path"       "9.9 km · 3 h 20 min" sun.max       260}
        {"Pine hollow"      "5.7 km · 1 h 50 min" tree          310}
        {"River bend"       "4.0 km · 1 h 10 min" water.waves   40}
        {"Sunrise point"    "3.5 km · 1 h 15 min" sun.max       350}
    }
    # The path of trail number n on its map: x and y from 0 to 1.
    proc path {n} {
        set points {}
        for {set k 0} {$k <= 7} {incr k} {
            lappend points [expr {0.08 + 0.12 * $k}] [expr {0.55 + 0.18 * sin($k * (0.9 + 0.37 * $n)) - 0.1 * cos($n + $k * 0.5)}]
        }
        return $points
    }
}
