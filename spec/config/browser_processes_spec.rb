require 'rails_helper'
require 'tmpdir'
require Rails.root.join('spec/support/browser_processes')

# Cucumber records the geckodriver and Firefox it starts and later kills only
# those. These use `sleep` processes as stand-ins; no browser is started.
RSpec.describe BrowserProcesses do
  let(:dir) { Dir.mktmpdir }
  let(:pidfile) { File.join(dir, 'pids', 'cucumber-browsers.pid') }
  let(:spawned) { [] }

  def spawn_sleeper
    Process.spawn('sleep', '30').tap { |pid| spawned << pid }
  end

  def alive?(pid)
    Process.waitpid(pid, Process::WNOHANG).nil?
  end

  after do
    spawned.each do |pid|
      Process.kill('KILL', pid)
      Process.wait(pid)
    rescue Errno::ESRCH, Errno::ECHILD
      nil
    end
    FileUtils.remove_entry(dir)
  end

  describe '.record' do
    it 'appends each pid to the pidfile, creating its directory' do
      described_class.record(101, pidfile: pidfile)
      described_class.record(202, pidfile: pidfile)

      expect(File.read(pidfile).split).to eq(%w[101 202])
    end

    it 'ignores a missing pid' do
      described_class.record(nil, pidfile: pidfile)

      expect(File).not_to exist(pidfile)
    end
  end

  describe '.sweep' do
    it 'does nothing without a pidfile' do
      expect { described_class.sweep(pidfile: pidfile) }.not_to raise_error
    end

    it 'kills a recorded browser process and removes the pidfile' do
      pid = spawn_sleeper
      described_class.record(pid, pidfile: pidfile)
      allow(described_class).to receive(:browser_process?).with(pid).and_return(true)

      described_class.sweep(pidfile: pidfile)

      Process.wait(pid)
      expect($CHILD_STATUS.termsig).to eq(Signal.list['KILL'])
      expect(File).not_to exist(pidfile)
    end

    it 'leaves a recorded pid alone once it belongs to another program' do
      pid = spawn_sleeper
      described_class.record(pid, pidfile: pidfile)

      described_class.sweep(pidfile: pidfile)

      expect(alive?(pid)).to be(true)
      expect(File).not_to exist(pidfile)
    end

    it 'skips a recorded pid that has already exited' do
      pid = spawn_sleeper
      Process.kill('KILL', pid)
      Process.wait(pid)
      described_class.record(pid, pidfile: pidfile)

      expect { described_class.sweep(pidfile: pidfile) }.not_to raise_error
    end
  end

  describe '.at_exit_sweep' do
    it 'sweeps in the process that registered it' do
      allow(described_class).to receive(:sweep)

      described_class.at_exit_sweep(owner_pid: 42, pid: 42, pidfile: pidfile)

      expect(described_class).to have_received(:sweep).with(pidfile: pidfile)
    end

    it 'leaves the browsers alone in a forked child' do
      allow(described_class).to receive(:sweep)

      described_class.at_exit_sweep(owner_pid: 42, pid: 43, pidfile: pidfile)

      expect(described_class).not_to have_received(:sweep)
    end
  end

  describe '.service_options' do
    let(:log_path) { Pathname.new(File.join(dir, 'geckodriver.log')) }

    it 'asks for a system-allocated BiDi port so overlapping runs do not share 9222' do
      options = described_class.service_options(env: {}, log_path: log_path)

      expect(options).to eq(args: %w[--websocket-port 0])
    end

    it 'adds a debug log when GECKODRIVER_LOG is set' do
      options = described_class.service_options(env: { 'GECKODRIVER_LOG' => '1' }, log_path: log_path)

      expect(options[:args]).to eq(%w[--websocket-port 0 --log debug])
      expect(options[:log]).to eq(log_path.to_s)
    end
  end

  describe '.with_start_lock' do
    let(:lock_path) { File.join(dir, 'start.lock') }

    def lock_free?(path)
      File.open(path, File::RDWR | File::CREAT) do |file|
        file.flock(File::LOCK_EX | File::LOCK_NB).tap { |got| file.flock(File::LOCK_UN) if got }
      end
    end

    it 'holds the lock for the block only and returns its value' do
      held = nil
      result = described_class.with_start_lock(path: lock_path) do
        held = !lock_free?(lock_path)
        :started
      end

      expect(held).to be(true)
      expect(result).to eq(:started)
      expect(lock_free?(lock_path)).to be_truthy
    end
  end

  describe '.verify_started' do
    it 'accepts a geckodriver that is still running' do
      process = instance_double(Selenium::WebDriver::ChildProcess, exited?: false)

      expect { described_class.verify_started(process, 4444) }.not_to raise_error
    end

    it 'fails when geckodriver exited at start' do
      process = instance_double(Selenium::WebDriver::ChildProcess, exited?: true)

      expect { described_class.verify_started(process, 4444) }
        .to raise_error(Selenium::WebDriver::Error::WebDriverError, /port 4444 taken/)
    end
  end

  describe 'RecordsService#launch' do
    let(:process) do
      instance_double(Selenium::WebDriver::ChildProcess, exited?: false).tap do |double|
        double.instance_variable_set(:@pid, 4242)
      end
    end
    let(:service) do
      started = process
      Class.new do
        attr_accessor :port

        define_method(:launch) do
          Object.new.tap { |manager| manager.instance_variable_set(:@process, started) }
        end
      end.new.extend(described_class::RecordsService)
    end

    it 'picks the port and starts geckodriver under the lock, then records it' do
      allow(described_class).to receive(:with_start_lock).and_yield
      allow(described_class).to receive(:free_port).and_return(50_123)
      allow(described_class).to receive(:record)

      service.launch

      expect(described_class).to have_received(:with_start_lock)
      expect(service.port).to eq(50_123)
      expect(described_class).to have_received(:record).with(4242)
    end
  end

  describe '.free_port' do
    it 'returns a port nothing is listening on' do
      port = described_class.free_port

      expect(port).to be_between(1, 65_535)
      expect { TCPServer.new('127.0.0.1', port).close }.not_to raise_error
    end
  end

  describe '.browser_process?' do
    it 'accepts geckodriver and Firefox as ps names them on macOS and Linux' do
      names = {
        1 => '/opt/homebrew/bin/geckodriver',
        2 => '/Applications/Firefox.app/Contents/MacOS/firefox',
        3 => 'firefox-bin',
        4 => 'geckodriver'
      }
      names.each { |pid, name| allow(described_class).to receive(:command_name).with(pid).and_return(name) }

      expect(names.keys.map { |pid| described_class.browser_process?(pid) }).to all(be(true))
    end

    it 'rejects any other program' do
      pid = spawn_sleeper

      expect(described_class.command_name(pid)).to end_with('sleep')
      expect(described_class.browser_process?(pid)).to be(false)
    end

    it 'rejects a pid with no process' do
      pid = spawn_sleeper
      Process.kill('KILL', pid)
      Process.wait(pid)

      expect(described_class.command_name(pid)).to be_nil
      expect(described_class.browser_process?(pid)).to be(false)
    end
  end
end
