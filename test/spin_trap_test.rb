require "spin_trap"

puts "version=#{SpinTrap::VERSION}"
puts "init_count=#{SpinTrap.init_count}"
puts "ascii=#{SpinTrap.label("ruby")}"
puts "trimmed=#{SpinTrap.label("  spinel  ")}"
puts "unicode=#{SpinTrap.label("ルビー ruby")}"
puts "tags=#{SpinTrap.join_tags(["ruby", "", "  ", "ルビー", nil, "native"])}"
puts "empty_tags=#{SpinTrap.join_tags([])}"

begin
  SpinTrap.label("   ")
  puts "blank_error=missed"
rescue ArgumentError => e
  puts "blank_error=#{e.message}"
end

begin
  SpinTrap.label(nil)
  puts "nil_error=missed"
rescue ArgumentError => e
  puts "nil_error=#{e.message}"
end
