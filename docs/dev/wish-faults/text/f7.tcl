text .t; pack .t; .t insert end abcdef; .t tag add sel 1.1 1.3; update
bind .t <<Selection>> {puts "Selection [.t tag ranges sel]"}
puts A; .t delete 1.0 1.4; update
puts B; .t tag remove sel 1.0 end; update; exit
