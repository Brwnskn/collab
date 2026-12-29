# Puts Apple's permission questions into the project in every language. Run by make_apple.py from the app folder.
require 'xcodeproj'
languages = ARGV
%w[ios macos].each do |system|
  project = Xcodeproj::Project.open("#{system}/Runner.xcodeproj")
  target = project.targets.find { |t| t.name == 'Runner' } or abort "no Runner in #{system}"
  words = project.main_group['Runner'].new_variant_group('InfoPlist.strings')
  languages.each { |code| words.new_reference("#{code}.lproj/InfoPlist.strings").name = code }
  target.resources_build_phase.add_file_reference(words)
  project.root_object.known_regions = (project.root_object.known_regions + languages).uniq
  project.save
  puts "#{system}: #{words.children.count} languages"
end
