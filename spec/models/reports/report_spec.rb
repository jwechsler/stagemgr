require 'rails_helper'

RSpec.describe Report, type: :model do
  describe '#report_filename' do
    subject(:report) { Report.new([], nil) }

    def filename_for(name)
      report.send(:report_filename, name)
    end

    it 'writes a bare filename to the system tmpdir' do
      path = filename_for('broadcast-log-1.csv')
      expect(File.dirname(path)).to eq(Dir.tmpdir)
      expect(File.basename(path)).to eq('broadcast-log-1.csv')
    end

    it 'parameterizes spaces and punctuation in the filename' do
      path = filename_for('Weekly Box Office (Final).csv')
      expect(File.basename(path)).to eq('weekly-box-office-final.csv')
    end

    # Regression: a production name containing "/" used to make File.dirname
    # report a phantom directory ("Los Regalos"), bypassing the tmpdir fallback
    # and raising Errno::ENOENT when File.new tried to open it for writing.
    it 'does not treat a slash in the name as a directory' do
      path = filename_for('Los Regalos/The Gifts (Peru)-attendees-1.csv')
      expect(File.dirname(path)).to eq(Dir.tmpdir)
      expect(File.basename(path)).to eq('los-regalos-the-gifts-peru-attendees-1.csv')
      expect(Dir.exist?(File.dirname(path))).to be(true)
    end

    it 'produces a writable path for a slashed name' do
      path = filename_for('A/B/C-report.csv')
      expect { File.write(path, 'ok') }.not_to raise_error
      File.delete(path) if File.exist?(path)
    end

    it 'falls back to tmpdir when the supplied directory does not exist' do
      path = filename_for('/nonexistent/path/report.csv')
      expect(File.dirname(path)).to eq(Dir.tmpdir)
      expect(File.basename(path)).to eq('nonexistent-path-report.csv')
      expect { File.write(path, 'ok') }.not_to raise_error
      File.delete(path) if File.exist?(path)
    end

    it 'honors an explicitly supplied directory that exists' do
      path = filename_for(File.join(Dir.tmpdir, 'audience-cohort.csv'))
      expect(File.dirname(path)).to eq(Dir.tmpdir)
      expect(File.basename(path)).to eq('audience-cohort.csv')
    end

    it 'defaults the extension to .csv when none is given' do
      path = filename_for('some-report')
      expect(File.extname(path)).to eq('.csv')
    end
  end

  describe '#without_only_full_group_by' do
    subject(:report) { Report.new([], nil) }

    # Under transactional tests the pool pins one connection to the example,
    # so lease_connection is the same connection the helper and the model
    # queries use.
    def session_sql_mode
      ActiveRecord::Base.lease_connection.select_value('SELECT @@SESSION.sql_mode')
    end

    def flags(sql_mode)
      sql_mode.split(',')
    end

    # Valid only without ONLY_FULL_GROUP_BY: orders by a column not in the GROUP BY.
    def loose_grouped_query
      FlexPassPayment.group("DATE_FORMAT(processed_on, '%Y-%m')").reorder(:processed_on).sum(:amount)
    end

    let!(:original_mode) { session_sql_mode }

    # Never leave the shared test connection relaxed. Spelled differently from
    # the helper's SET so the restore-failure stubs below do not match it.
    after do
      conn = ActiveRecord::Base.lease_connection
      conn.execute("SET @@SESSION.sql_mode = #{conn.quote(original_mode)}")
    end

    it 'starts from a strict session' do
      expect(flags(original_mode)).to include('ONLY_FULL_GROUP_BY')
    end

    it 'removes only ONLY_FULL_GROUP_BY inside the block' do
      inside = report.send(:without_only_full_group_by) { session_sql_mode }
      expect(flags(inside)).to eq(flags(original_mode) - ['ONLY_FULL_GROUP_BY'])
    end

    it 'restores the exact original sql_mode after the block' do
      report.send(:without_only_full_group_by) { session_sql_mode }
      expect(session_sql_mode).to eq(original_mode)
    end

    it 'returns the value of the block' do
      expect(report.send(:without_only_full_group_by) { :done }).to eq(:done)
    end

    it 'restores the original sql_mode and re-raises when the block raises' do
      expect { report.send(:without_only_full_group_by) { raise ArgumentError, 'boom' } }
        .to raise_error(ArgumentError, 'boom')
      expect(session_sql_mode).to eq(original_mode)
    end

    it 'restores the original sql_mode when the block returns early' do
      early_return = lambda do
        report.send(:without_only_full_group_by) { return :early }
      end
      expect(early_return.call).to eq(:early)
      expect(session_sql_mode).to eq(original_mode)
    end

    it 'restores the outer relaxed mode after a nested block and the original after the outer' do
      outer_after_inner = report.send(:without_only_full_group_by) do
        relaxed = session_sql_mode
        report.send(:without_only_full_group_by) { session_sql_mode }
        [relaxed, session_sql_mode]
      end
      expect(outer_after_inner.first).to eq(outer_after_inner.last)
      expect(flags(outer_after_inner.last)).not_to include('ONLY_FULL_GROUP_BY')
      expect(session_sql_mode).to eq(original_mode)
    end

    it 'runs model queries inside the block on the relaxed connection' do
      expect { report.send(:without_only_full_group_by) { loose_grouped_query } }.not_to raise_error
      expect { loose_grouped_query }.to raise_error(ActiveRecord::StatementInvalid, /only_full_group_by/)
    end

    it 'discards the connection and re-raises when the restore fails after a clean block' do
      conn = ActiveRecord::Base.lease_connection
      allow(conn).to receive(:execute).and_call_original
      allow(conn).to receive(:execute).with(/SET SESSION sql_mode = #{Regexp.escape(conn.quote(original_mode))}/)
                                      .and_raise(ActiveRecord::ConnectionFailed, 'gone')
      allow(conn).to receive(:throw_away!)

      expect { report.send(:without_only_full_group_by) { :ok } }.to raise_error(ActiveRecord::ConnectionFailed)
      expect(conn).to have_received(:throw_away!)
    end

    it 'discards the connection and keeps the block error when both the block and the restore fail' do
      conn = ActiveRecord::Base.lease_connection
      allow(conn).to receive(:execute).and_call_original
      allow(conn).to receive(:execute).with(/SET SESSION sql_mode = #{Regexp.escape(conn.quote(original_mode))}/)
                                      .and_raise(ActiveRecord::ConnectionFailed, 'gone')
      allow(conn).to receive(:throw_away!)

      expect { report.send(:without_only_full_group_by) { raise ArgumentError, 'boom' } }
        .to raise_error(ArgumentError, 'boom')
      expect(conn).to have_received(:throw_away!)
    end
  end
end
