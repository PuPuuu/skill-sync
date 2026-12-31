# macOS: import newly created global skills, then let Skillshare own distribution.
require "yaml"
require "json"
require "open3"
require "find"
require "fiddle/import"
require "fileutils"
require "logger"

module Darwin
  extend Fiddle::Importer
  dlload Fiddle.dlopen(nil)
  extern "int renamex_np(const char *, const char *, unsigned int)"
  def self.move(from, to)
    # RENAME_EXCL: never replace an entry, even if another writer wins the race.
    raise SystemCallError.new("renamex_np", Fiddle.last_error) unless renamex_np(from, to, 4).zero?
  end
end

File.umask(0077)
HOME_DIR = Dir.home
STATE = File.join(HOME_DIR, ".local/share/skillshare/auto-share")
CLI = "/opt/homebrew/bin/skillshare"
FileUtils.mkdir_p(STATE)
lock = File.open(File.join(STATE, "lock"), "a")
exit unless lock.flock(File::LOCK_EX | File::LOCK_NB)
LOG = Logger.new(File.join(STATE, "events.log"), 2, 262144)
cfg = YAML.safe_load(File.read(File.join(HOME_DIR, ".config/skillshare/config.yaml")))
source = cfg.fetch("sources").fetch("skills")
abort "Expected a real local Skillshare source" unless source == File.join(HOME_DIR, ".config/skillshare/skills") && File.realpath(source) == source && File.owned?(source)
abort "Only merge mode is supported" unless cfg.fetch("mode") == "merge"
roots = cfg.fetch("targets").values.map { |target| target["skills"] }.compact.select do |s|
  s.fetch("enabled", true) && s.fetch("mode", "merge") == "merge"
end.map { |s| s.fetch("path") }
roots << File.join(HOME_DIR, ".codex/skills")
roots.uniq!
roots.select! do |d|
  d.start_with?(HOME_DIR + "/.") && d.end_with?("/skills") && d != source && File.directory?(d) && File.owned?(d) && File.realpath(d) == d
end

def candidates(dir)
  Dir.children(dir).select { |n| n.match?(/\A[[:alnum:]][[:alnum:]_.-]*\z/) && !n.start_with?("alma-") }.map { |n| File.join(dir, n) }
end

def ready?(dir)
  doc = File.join(dir, "SKILL.md")
  return false unless File.file?(doc) && !File.symlink?(doc) && File.size(doc) > 0
  Find.find(dir, ignore_error: false) do |path|
    st = File.lstat(path)
    return false unless st.owned? && (st.file? || st.directory?) && st.mtime < Time.now - 5
    return false if File.basename(path).match?(/\A(?:\.git|\.env(?:\..*)?|\.no-share|.*\.(?:pem|p12|key))\z/i)
  end
  true
end

def import(dir, dest)
  out, _, status = Open3.capture3(CLI, "audit", dir, "-g", "--format", "json")
  summary = JSON.parse(out).fetch("summary")
  unless status.success? && summary["scanned"].to_i > 0 && summary["failed"] == 0 && summary["scanErrors"] == 0 && ready?(dir)
    LOG.warn("Review required: #{dir}")
    return
  end
  Darwin.move(dir, dest)
  begin
    File.symlink(dest, dir)
  rescue SystemCallError
    Darwin.move(dest, dir) unless File.exist?(dir) || File.symlink?(dir)
    raise
  end
  LOG.info("Shared #{dir}")
end

baseline = File.join(STATE, "existing.json")
if ARGV == ["--init"]
  existing = roots.flat_map { |d| candidates(d) }.reject { |p| File.symlink?(p) }
  File.open(baseline, "wx") { |f| f.write(JSON.pretty_generate(existing)) }
  exit
end
existing = JSON.parse(File.read(baseline))
groups = roots.flat_map { |d| candidates(d) }.group_by { |p| File.basename(p).downcase }
groups.each_value do |paths|
  next if paths.size != 1
  dir = paths.first
  dest = File.join(source, File.basename(dir))
  next if existing.include?(dir) || File.symlink?(dir) || !File.directory?(dir) || File.exist?(dest) || File.symlink?(dest)
  begin
    import(dir, dest) if ready?(dir)
  rescue StandardError => e
    LOG.error("#{dir}: #{e.class} #{e.message.lines.first.to_s[0,160]}")
  end
end

# Record only successful syncs so transient failures will retry on the next tick.
snapshot = File.join(STATE, "synced.json")
names = candidates(source).select { |p| File.file?(File.join(p, "SKILL.md")) }.sort
last = File.exist?(snapshot) ? JSON.parse(File.read(snapshot)) : []
if (names - last).any?
  _, _, status = Open3.capture3(CLI, "sync", "-g", "-q")
  unless status.success?
    LOG.error("Sync failed; inspect skillshare sync -g -n")
    exit 1
  end
  LOG.info("Synced #{names.size} non-Alma skills")
end
if names != last
  File.write(snapshot + ".tmp", JSON.generate(names))
  File.rename(snapshot + ".tmp", snapshot)
end
