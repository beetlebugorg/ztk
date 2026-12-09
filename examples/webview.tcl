# A notes app with its list in Tcl and its editor in a web page. The page
# calls Tcl with ztk.call, and Tcl sends events to the page with emit.
# docs/widgets/webview.md shows the parts. Run it with the grant:
#
#   ztk --allow webview examples/webview.tcl
# ztk only: it uses ztk::webview. tests/shots.sh does not run it in wish.

wm title . Notes
set notes [dict create 1 {title Welcome body {Edit me in the page.}} 2 {title Ideas body {A web view in a ztk app.}}]

ttk::frame .side -padding 6
listbox .side.list -width 18 -exportselection 0
pack .side.list -fill y -expand 1
ztk::webview .page -width 420 -height 300 -html {<!doctype html>
<html><head><title>Notes</title><style>
  body { font: 15px system-ui, sans-serif; margin: 12px; }
  textarea { width: 100%; height: 200px; font: inherit; }
</style></head><body>
<h3 id="title"></h3>
<textarea id="body"></textarea>
<p><button id="save">Save</button> <span id="state"></span></p>
<script>
  let id = null;
  ztk.on('show', note => {
    id = note.id;
    title.textContent = note.title;
    body.value = note.body;
    state.textContent = '';
  });
  save.onclick = async () => {
    const n = await ztk.call('save', id, body.value);
    state.textContent = 'Saved, ' + n + ' characters';
  };
</script></body></html>}
pack .side -side left -fill y
pack .page -side left -fill both -expand 1

proc refresh {} {
    .side.list delete 0 end
    dict for {id n} $::notes { .side.list insert end [dict get $n title] }
}
proc show {} {
    set i [.side.list curselection]
    if {$i eq ""} return
    set id [lindex [dict keys $::notes] $i]
    set n [dict get $::notes $id]
    package require ztcl::json
    .page emit -json show [ztcl::json object id [ztcl::json number $id] \
        title [ztcl::json string [dict get $n title]] body [ztcl::json string [dict get $n body]]]
}
proc save {id body} {
    dict set ::notes $id body $body
    string length $body
}
.page bind save save
bind .side.list <<ListboxSelect>> show
bind .page <<WebviewLoaded>> {.side.list selection set 0; show}
refresh
