# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# A window in five languages with msgcat. The menu Language changes each
# text at once: the menus, the title, the labels, the buttons, the date
# of clock -locale, and the dialogs, whose buttons Tk reads from the
# messages of the namespace ::tk.
#
#   ztk examples/i18n.tcl ?--lang LOCALE? ?--date SECONDS?
#
# --lang gives the first locale, such as de or zh_cn. With no --lang,
# the locale is the one of msgcat: of LC_ALL, LC_MESSAGES, or LANG.
# --date gives the date of the window, the time of the clock by default.
package require msgcat
namespace import msgcat::mc

# The texts of each locale. The source texts are English.
msgcat::mcmset es {
    File Archivo Language Idioma Help Ayuda
    "New message" "Mensaje nuevo" Quit Salir "About…" "Acerca de…"
    "Hello, %1\$s!" "¡Hola, %1\$s!"
    messages.one "Tienes %d mensaje nuevo."
    messages.other "Tienes %d mensajes nuevos."
    "Today is %s." "Hoy es %s."
    date.format "%A, %e de %B de %Y"
    "Translations" "Traducciones"
    "This window shows its texts in the language of the menu Language." "Esta ventana muestra sus textos en el idioma del menú Idioma."
}
msgcat::mcmset de {
    File Datei Language Sprache Help Hilfe
    "New message" "Neue Nachricht" Quit Beenden "About…" "Über…"
    "Hello, %1\$s!" "Hallo, %1\$s!"
    messages.one "Sie haben %d neue Nachricht."
    messages.other "Sie haben %d neue Nachrichten."
    "Today is %s." "Heute ist %s."
    date.format "%A, %e. %B %Y"
    "Translations" "Übersetzungen"
    "This window shows its texts in the language of the menu Language." "Dieses Fenster zeigt seine Texte in der Sprache des Menüs Sprache."
}
msgcat::mcmset fr {
    File Fichier Language Langue Help Aide
    "New message" "Nouveau message" Quit Quitter "About…" "À propos…"
    "Hello, %1\$s!" "Bonjour, %1\$s !"
    messages.one "Vous avez %d nouveau message."
    messages.other "Vous avez %d nouveaux messages."
    "Today is %s." "Nous sommes le %s."
    date.format "%A %e %B %Y"
    "Translations" "Traductions"
    "This window shows its texts in the language of the menu Language." "Cette fenêtre montre ses textes dans la langue du menu Langue."
}
msgcat::mcmset zh {
    File 文件 Language 语言 Help 帮助
    "New message" 新消息 Quit 退出 "About…" 关于…
    "Hello, %1\$s!" "%1\$s，你好！"
    messages.other "你有 %d 条新消息。"
    "Today is %s." "今天是%s。"
    date.format "%Y年%m月%d日 %A"
    "Translations" 翻译
    "This window shows its texts in the language of the menu Language." 此窗口以“语言”菜单中的语言显示文字。
}
# The texts of the root locale: the forms of the plural in English.
msgcat::mcmset {} {
    messages.one "You have %d new message."
    messages.other "You have %d new messages."
    date.format "%A, %B %e, %Y"
}

# The names of the days and the months for clock format -locale.
namespace eval ::tcl::clock {
    ::msgcat::mcset es DAYS_OF_WEEK_FULL {domingo lunes martes miércoles jueves viernes sábado}
    ::msgcat::mcset es MONTHS_FULL {enero febrero marzo abril mayo junio julio agosto septiembre octubre noviembre diciembre}
    ::msgcat::mcset de DAYS_OF_WEEK_FULL {Sonntag Montag Dienstag Mittwoch Donnerstag Freitag Samstag}
    ::msgcat::mcset de MONTHS_FULL {Januar Februar März April Mai Juni Juli August September Oktober November Dezember}
    ::msgcat::mcset fr DAYS_OF_WEEK_FULL {dimanche lundi mardi mercredi jeudi vendredi samedi}
    ::msgcat::mcset fr MONTHS_FULL {janvier février mars avril mai juin juillet août septembre octobre novembre décembre}
    ::msgcat::mcset zh DAYS_OF_WEEK_FULL {星期日 星期一 星期二 星期三 星期四 星期五 星期六}
    ::msgcat::mcset zh MONTHS_FULL {一月 二月 三月 四月 五月 六月 七月 八月 九月 十月 十一月 十二月}
}

# The buttons of the dialogs of Tk come from the namespace ::tk.
namespace eval ::tk {
    ::msgcat::mcmset es {OK Aceptar Cancel Cancelar}
    ::msgcat::mcmset de {OK OK Cancel Abbrechen}
    ::msgcat::mcmset fr {OK OK Cancel Annuler}
    ::msgcat::mcmset zh {OK 确定 Cancel 取消}
}

namespace eval i18n {
    # The languages of the menu, each with its name in its own language.
    variable langs {en English es Español de Deutsch fr Français zh 中文}
    variable lang en
    variable count 3
    variable seconds ""
}

# The plural form of a count in the language of the locale.
proc i18n::form {n} {
    switch -- [lindex [split [msgcat::mclocale] _] 0] {
        fr { expr {$n < 2 ? "one" : "other"} }
        zh { return other }
        default { expr {$n == 1 ? "one" : "other"} }
    }
}

# Each text of the window in the locale of msgcat. The menus change by
# the index of each entry, so the code keeps the English source texts.
proc i18n::relabel {} {
    variable count
    variable seconds
    wm title . [mc Translations]
    .menu entryconfigure 0 -label [mc File]
    .menu entryconfigure 1 -label [mc Language]
    .menu entryconfigure 2 -label [mc Help]
    .menu.file entryconfigure 0 -label [mc "New message"]
    .menu.file entryconfigure 2 -label [mc Quit]
    .menu.help entryconfigure 0 -label [mc "About…"]
    .body.hello configure -text [mc "Hello, %1\$s!" Ana]
    .body.count configure -text [mc messages.[form $count] $count]
    set date [clock format $seconds -format [mc date.format] -locale [msgcat::mclocale] -gmt 1]
    .body.date configure -text [mc "Today is %s." $date]
    .body.new configure -text [mc "New message"]
    .body.about configure -text [mc "About…"]
}

# The choice of the menu Language.
proc i18n::setLang {} {
    variable lang
    msgcat::mclocale $lang
    relabel
}

proc i18n::newMessage {} {
    variable count
    incr count
    relabel
}

proc i18n::about {} {
    tk_messageBox -parent . -title [mc "About…"] -type okcancel \
        -message [mc "This window shows its texts in the language of the menu Language."]
}

proc i18n::build {} {
    variable langs
    menu .menu -tearoff 0
    menu .menu.file -tearoff 0
    menu .menu.lang -tearoff 0
    menu .menu.help -tearoff 0
    .menu add cascade -menu .menu.file
    .menu add cascade -menu .menu.lang
    .menu add cascade -menu .menu.help
    .menu.file add command -command i18n::newMessage
    .menu.file add separator
    .menu.file add command -command exit
    foreach {code name} $langs {
        .menu.lang add radiobutton -label $name -value $code -variable i18n::lang -command i18n::setLang
    }
    .menu.help add command -command i18n::about
    . configure -menu .menu

    ttk::frame .body -padding 24
    ttk::label .body.hello -font {TkHeadingFont 18}
    ttk::label .body.count
    ttk::label .body.date
    ttk::frame .body.sp -height 12
    ttk::button .body.new -command i18n::newMessage
    ttk::button .body.about -command i18n::about
    grid .body.hello - -sticky w
    grid .body.count - -sticky w -pady {8 0}
    grid .body.date - -sticky w -pady {4 0}
    grid .body.sp
    grid .body.new .body.about -sticky w -padx {0 8}
    pack .body -fill both -expand 1
}

# The options, then the window in the first locale.
foreach {opt value} $argv {
    switch -- $opt {
        --lang { msgcat::mclocale $value }
        --date { set i18n::seconds $value }
        default { puts stderr "usage: ztk i18n.tcl ?--lang LOCALE? ?--date SECONDS?"; exit 1 }
    }
}
if {$i18n::seconds eq ""} { set i18n::seconds [clock seconds] }
# The language of the menu: the first of the locale that it has.
set i18n::lang en
foreach code [msgcat::mcpreferences] {
    if {[dict exists $i18n::langs $code]} { set i18n::lang $code; break }
}
i18n::build
i18n::relabel
