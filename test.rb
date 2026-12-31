# Exercise the real Skillshare CLI in an isolated macOS home directory.
require 'tmpdir'
require 'yaml'
require 'fileutils'
require 'json'

HELPER = File.expand_path('auto-share.rb', __dir__)

def fixture(root, name)
  dir = File.join(root, name)
  Dir.mkdir(dir)
  doc = File.join(dir, 'SKILL.md')
  File.write(doc, "---\nname: #{name}\ndescription: Temporary test fixture only\n---\nTest.\n")
  File.utime(Time.now - 20, Time.now - 20, doc, dir)
  dir
end

Dir.mktmpdir('skill-sync-test-', '/private/tmp') do |tmp|
  home = File.realpath(tmp)
  source = File.join(home, '.config/skillshare/skills')
  dirs = {'omp' => home + '/.omp/agent/skills', 'claude' => home + '/.claude/skills',
          'universal' => home + '/.agents/skills'}
  codex = home + '/.codex/skills'
  FileUtils.mkdir_p([source, codex] + dirs.values)
  config = {'sources' => {'skills' => source}, 'mode' => 'merge', 'updates' => {'auto_check' => false},
            'targets' => dirs.transform_values { |d| {'skills' => {'path' => d}} }}
  File.write(File.join(File.dirname(source), 'config.yaml'), config.to_yaml)
  env = {'HOME' => home, 'PATH' => '/opt/homebrew/bin:/usr/bin:/bin', 'LANG' => 'en_US.UTF-8',
         'XDG_CONFIG_HOME' => home + '/.config', 'XDG_DATA_HOME' => home + '/.local/share',
         'XDG_CACHE_HOME' => home + '/.cache'}
  run = lambda do |*args|
    system(env, '/usr/bin/ruby', HELPER, *args, unsetenv_others: true, chdir: home, exception: true)
  end
  fixture(dirs['claude'], 'legacy')
  run.call('--init')
  fixture(dirs['omp'], 'from-omp')
  fixture(codex, 'from-codex')
  fixture(dirs['claude'], 'from-claude')
  fixture(dirs['omp'], 'conflict')
  fixture(codex, 'conflict')
  private_dir = fixture(codex, 'local-only')
  FileUtils.touch(File.join(private_dir, '.no-share'), mtime: Time.now - 20)
  File.utime(Time.now - 20, Time.now - 20, private_dir)
  linked = fixture(codex, 'linked')
  File.symlink(private_dir, File.join(linked, 'pointer'))
  File.utime(Time.now - 20, Time.now - 20, linked)
  run.call
  %w[from-omp from-codex from-claude].each do |name|
    doc = File.join(source, name, 'SKILL.md')
    raise "Missing #{name}" unless File.file?(doc)
    dirs.each do |agent, dir|
      raise "Not shared to #{agent}: #{name}" unless File.identical?(doc, File.join(dir, name, 'SKILL.md'))
    end
  end
  raise 'Origin not linked' unless File.identical?(source + '/from-codex', codex + '/from-codex')
  %w[legacy conflict local-only linked].each do |name|
    raise "Unexpected import: #{name}" if File.exist?(File.join(source, name))
  end
  run.call
  events = File.readlines(home + '/.local/share/skillshare/auto-share/events.log')
  raise 'Repeated sync or import error' unless events.count { |l| l.include?('Synced') } == 1 && events.none? { |l| l.include?('ERROR') }
  puts 'PASS: OMP, Codex, Claude, duplicate names, baseline, opt-out, symlinks and idle run'
end
