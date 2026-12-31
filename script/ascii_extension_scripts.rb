#!/usr/bin/ruby
# Rewrites extension scripts in place so they hold only ASCII: every other
# character becomes its \uXXXX escape, which means the same in a string, a
# regular expression and a comment.
#
# Safari reads an extension's background scripts in its own default text
# encoding, which follows the Mac's language. On a Mac set to Chinese, Japanese
# or Traditional Chinese that isn't UTF-8, the words the readers look for turned
# into broken regular expressions, and the extension never started.
abort "usage: ascii_extension_scripts.rb FILE..." if ARGV.empty?

ARGV.each do |path|
  text = File.binread(path).force_encoding(Encoding::UTF_8)
  abort "SCRIPT_NOT_UTF8 #{path}" unless text.valid_encoding?
  # "\é" would become "\\u00e9" with the backslash taken twice.
  abort "SCRIPT_ESCAPED_NON_ASCII #{path}" if text =~ /\\[^\x00-\x7f]/
  ascii = text.gsub(/[^\x00-\x7f]/) do |character|
    character.encode(Encoding::UTF_16BE).unpack("n*").map { |unit| format("\\u%04x", unit) }.join
  end
  abort "SCRIPT_NOT_ASCII #{path}" unless ascii.ascii_only?
  File.binwrite(path, ascii)
end
