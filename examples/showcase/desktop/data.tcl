# The sample mail: the folders with their counts, and the messages of
# the inbox as {from subject date body}.
namespace eval mail {
    variable folders {
        inbox  Inbox   4  {}
        drafts Drafts  1  {}
        sent   Sent    "" {}
        lists  Lists   "" {}
        tcl    tcl-core 12 lists
        zig    zig-news 3  lists
        arch   Archive "" {}
    }
    variable messages {
        {"Build bot" "Nightly build: all 3 platforms pass" 09:14
         "The nightly build of main finished.\n\nLinux, macOS, and Windows pass: 1,730 tests.\nThe web build is 2.1 MB."}
        {"Harbor team" "Notes from the Tuesday review" 08:52
         "Thanks to all for the review.\n\nWe keep the new toolbar, and move the search field to the right."}
        {"Docs site" "Your page has 3 new comments" Yesterday
         "The page Geometry managers has 3 new comments."}
        {"Release desk" "Beta 13 is out" Yesterday
         "The release has the Zig API in C, Go, and Rust."}
        {"Calendar" "Design sync moved to 3 PM" Mon
         "The design sync on Thursday starts at 3 PM."}
    }
}
