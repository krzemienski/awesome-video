require 'json'
require 'uri'

README = 'README.md'
CONTENTS = 'contents.json'

TRACKING_PARAMS = %w[utm_source utm_medium utm_campaign utm_term utm_content gclid fbclid mc_cid mc_eid ref source].freeze

# The website's duplicate-address rule: protocol, www., tracking parameters,
# fragment, final slash and letter case do not make a different address.
def address_key(address)
  uri = URI.parse(address.strip.gsub(/%28/i, '(').gsub(/%29/i, ')').gsub(/[^\x21-\x7e]|[|^`{}\[\]"<>\\]/) { |c| URI.encode_www_form_component(c) })
  host = uri.host.to_s.downcase.sub(/\Awww\./, '')
  host = 'medium.com' if host == 'link.medium.com'
  query = uri.query.to_s.split('&').reject { |pair| pair.empty? || TRACKING_PARAMS.include?(pair.split('=').first.to_s.downcase) }
  path = uri.path.to_s.sub(%r{/+\z}, '')
  "#{host}#{path}#{query.empty? ? '' : "?#{query.join('&')}"}".downcase
end

# Each entry is listed once, under its first category. When two entries share an
# address, the one that comes first in contents.json is printed.
def entries_by_category(data)
  known = data['categories'].map { |category| category['id'] }
  seen = {}
  data['projects'].each_with_object(Hash.new { |hash, id| hash[id] = [] }) do |project, groups|
    id = Array(project['category']).first
    abort "Unknown category #{id.inspect} for #{project['homepage']}" unless known.include?(id)

    check_address(project)
    key = address_key(project['homepage'])
    next if seen[key]

    seen[key] = true
    groups[id] << project
  end
end

# Line breaks and repeated spaces would split or distort the one-line entry.
def one_line(text)
  text.to_s.gsub(/\s+/, ' ').strip
end

def check_address(project)
  address = project['homepage']
  if address.is_a?(String) && address.strip =~ %r{\Ahttps?://[^\s/<>]+\.[^\s<>]+\z}
    begin
      address_key(address) # URI.parse rejects a bad port or percent escape
      return
    rescue URI::Error
      # reported below, with the entry's name
    end
  end

  abort "Missing or malformed address #{address.inspect} for entry #{project['title'].inspect}"
end

def format_entry(project)
  title = one_line(project['title']).tr('[]', '()')
  address = project['homepage'].strip.gsub('(', '%28').gsub(')', '%29')
  description = one_line(project['description'])
  "- [#{title}](#{address})#{description.empty? ? '' : " - #{description}"}\n"
end

# The category tree without the branches that hold no entries.
def category_tree(categories, entries, parent = nil, depth = 2)
  categories.select { |category| category['parent'] == parent }.filter_map do |category|
    node = {
      category: category,
      depth: depth,
      entries: entries.fetch(category['id'], []).sort_by { |p| [p['title'].downcase, p['title']] },
      children: category_tree(categories, entries, category['id'], depth + 1)
    }
    node unless node[:entries].empty? && node[:children].empty?
  end
end

def flatten_tree(nodes)
  nodes.flat_map { |node| [node, *flatten_tree(node[:children])] }
end

def output_section(node)
  category = node[:category]
  output = "#{'#' * node[:depth]} #{category['title']}\n\n"
  output << "*#{category['description']}*\n\n" unless category['description'].to_s.empty?
  output << node[:entries].map { |project| format_entry(project) }.join << "\n" unless node[:entries].empty?
  output
end

# GitHub's heading anchor: link text only, lowercase, punctuation dropped, each
# space a hyphen. A repeated heading gets -1, -2, ... in document order.
def anchor(text, used)
  plain = text.gsub(/!\[[^\]]*\]\([^)]*\)/, '').gsub(/\[([^\]]*)\]\([^)]*\)/, '\1')
  base = plain.downcase.gsub(/[^\p{Word}\- ]/, '').tr(' ', '-')
  candidate = base
  number = 0
  candidate = "#{base}-#{number += 1}" while used[candidate]
  used[candidate] = true
  candidate
end

def headings(markdown)
  markdown.gsub(/<!--.*?-->/m, '').scan(/^\#{1,6} +(.*?) *$/).flatten
end

def output_readme(data)
  nodes = flatten_tree(category_tree(data['categories'], entries_by_category(data)))
  header = "#{data['header'].strip}\n\n"
  body = nodes.map { |node| output_section(node) }.join
  body << "## Contributing\n\n#{data['header_contributing'].strip}\n"

  used = {}
  (headings(header) + ['Contents']).each { |text| anchor(text, used) }
  links = nodes.map do |node|
    title = node[:category]['title']
    "#{'  ' * (node[:depth] - 2)}- [#{title}](##{anchor(title, used)})\n"
  end

  "#{header}## Contents\n\n#{links.join}\n#{body}"
end

data = JSON.parse(File.read(CONTENTS, encoding: 'utf-8'))
File.write(README, output_readme(data))
puts "Wrote #{README} :-)"
