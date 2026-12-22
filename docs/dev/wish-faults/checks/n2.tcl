trace add variable c write {error boom;list}; menu .m -tearoff 0
puts "[catch {.m add checkbutton -label Check -variable c} m] $m"; puts "label=[.m entrycget 0 -label]"; flush stdout
