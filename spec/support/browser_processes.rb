# frozen_string_literal: true

require 'fileutils'
require 'open3'
require 'socket'
require 'tmpdir'

# Tracks the geckodriver and Firefox processes this checkout's Cucumber run
# starts, so the run can clean up after itself without touching a browser
# that belongs to another checkout's run or to a developer.
#
# Firefox on macOS does not always exit when its WebDriver session closes.
# Each run records the PIDs it starts in a pidfile under its own tmp/pids/;
# the next run in the same checkout kills whatever on that list is still
# alive, and the run itself kills its leftovers when it exits. A PID is only
# killed while `ps` still names it geckodriver or firefox, so a PID the system
# has since handed to another program is left alone.
#
# geckodriver gives each Firefox a system-allocated Marionette port (no
# --marionette-port is passed and no profile sets marionette.port), and
# service_options asks for a system-allocated BiDi port, so another
# checkout's browser cannot hold either of this run's ports.
#
# geckodriver's own port is chosen and bound under a machine-wide lock (see
# RecordsService), because Selenium only serializes starts per chosen port:
# two runs that pick the same or neighbouring ports at the same moment can
# end up with one geckodriver failing to bind ("Address already in use")
# while its run talks to the other run's geckodriver.
#
# Loaded by features/support/env.rb; specced in
# spec/config/browser_processes_spec.rb.
module BrowserProcesses
  PIDFILE = Rails.root.join('tmp/pids/cucumber-browsers.pid')
  # Basenames `ps -o comm=` gives on macOS (full path) and Linux (15 chars).
  COMMAND_NAMES = %w[geckodriver firefox firefox-bin].freeze
  # Shared by every checkout's Cucumber run on this machine (per user on macOS).
  START_LOCK = File.join(Dir.tmpdir, 'stagemgr-cucumber-geckodriver-start.lock')

  # Extended onto the Firefox::Service: picks a free port and starts
  # geckodriver while holding START_LOCK, checks it is still running, and
  # records it. selenium-webdriver 4.16 exposes no reader for the process,
  # hence the ivars.
  module RecordsService
    def launch
      BrowserProcesses.with_start_lock do
        self.port = BrowserProcesses.free_port
        super.tap do |manager|
          process = manager.instance_variable_get(:@process)
          BrowserProcesses.verify_started(process, port)
          BrowserProcesses.record(process.instance_variable_get(:@pid))
        end
      end
    end
  end

  # Extended onto the Capybara driver: records Firefox once its session exists.
  module RecordsBrowser
    def browser
      starting = @browser.nil?
      super.tap { |session| BrowserProcesses.record(session.capabilities['moz:processID']) if starting }
    end
  end

  module_function

  # Options for Selenium::WebDriver::Service.firefox.
  #
  # `--websocket-port 0` lets Firefox pick its WebDriver BiDi port. geckodriver
  # otherwise tells every Firefox to listen on 9222; when two runs overlap,
  # the second Firefox cannot bind it, gives up after five seconds and shuts
  # itself down mid-navigation ("Browsing context has been discarded"), and
  # every later scenario in that run fails with InvalidSessionIdError.
  #
  # GECKODRIVER_LOG=1 sends a debug log (ports, every command) to
  # log/geckodriver.log.
  def service_options(env: ENV, log_path: Rails.root.join('log/geckodriver.log'))
    options = { args: %w[--websocket-port 0] }
    return options if env['GECKODRIVER_LOG'].blank?

    options.merge(log: log_path.to_s, args: options[:args] + %w[--log debug])
  end

  # Holds an exclusive lock on START_LOCK for the block, so no other run on
  # this machine picks or binds a geckodriver port meanwhile.
  def with_start_lock(path: START_LOCK)
    File.open(path, File::RDWR | File::CREAT, 0o644) do |file|
      file.flock(File::LOCK_EX)
      yield
    end
  end

  # Selenium treats anything listening on the port as its geckodriver, so a
  # geckodriver that exited at once (port taken) would go unnoticed.
  def verify_started(process, port)
    return if process && !process.exited?

    raise Selenium::WebDriver::Error::WebDriverError, "geckodriver exited at start (port #{port} taken?)"
  end

  # Runs the sweep only in the process that registered it, so a forked child
  # exiting cannot kill the parent run's browser.
  def at_exit_sweep(owner_pid:, pid: Process.pid, pidfile: PIDFILE)
    sweep(pidfile: pidfile) if pid == owner_pid
  end

  # A port no one is listening on now, for this run's geckodriver. Selenium
  # would otherwise start at 4444 for every run on the machine.
  def free_port
    server = TCPServer.new('127.0.0.1', 0)
    server.addr[1]
  ensure
    server&.close
  end

  def record(pid, pidfile: PIDFILE)
    return unless pid.is_a?(Integer) && pid.positive?

    FileUtils.mkdir_p(File.dirname(pidfile))
    File.open(pidfile, 'a') { |file| file.puts(pid) }
  end

  def sweep(pidfile: PIDFILE)
    return unless File.exist?(pidfile)

    File.read(pidfile).split.map(&:to_i).each { |pid| kill(pid) if browser_process?(pid) }
    File.delete(pidfile)
  end

  def browser_process?(pid)
    command = command_name(pid)
    !command.nil? && COMMAND_NAMES.include?(File.basename(command))
  end

  def command_name(pid)
    output, status = Open3.capture2('ps', '-o', 'comm=', '-p', pid.to_s)
    status.success? && !output.strip.empty? ? output.strip : nil
  rescue Errno::ENOENT
    nil
  end

  def kill(pid)
    Process.kill('KILL', pid)
  rescue Errno::ESRCH, Errno::EPERM
    nil
  end
end
