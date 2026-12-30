require 'rails_helper'

RSpec.describe NoticeDigest do
  include ActiveSupport::Testing::TimeHelpers

  let(:directory) { Pathname.new(Dir.mktmpdir) }
  let(:tuesday) { Time.zone.local(2027, 1, 19, 8) }
  let(:mails) { ActionMailer::Base.deliveries }

  before do
    allow(NoticeLog).to receive(:directory).and_return(directory)
    mails.clear
  end

  after { FileUtils.remove_entry(directory) }

  def report(at, source: 'https://cdn.example.net', **fields)
    travel_to(at) do
      NoticeLog.write('policy-reports', { source: source, rule: 'script-src-elem',
                                          page: 'https://www.example.org/tickets/productions' }.merge(fields))
    end
  end

  def limit_notice(at, refused: false)
    travel_to(at) do
      NoticeLog.write('rate-limits', rule: 'scanner/ip', ip: '203.0.113.7', limit: 3000, period: 300, refused: refused)
    end
  end

  def run(at)
    travel_to(at) { described_class.perform }
  end

  def body(mail = mails.last)
    mail.html_part ? mail.html_part.decoded : mail.body.decoded
  end

  it 'emails a new source once, with its count, page and log lines' do
    2.times { report(tuesday - 1.hour) }
    run(tuesday)

    expect(mails.size).to eq(1)
    expect(mails.last.to).to eq([Rails.configuration.x.email_address['supervisor_notifications']])
    expect(mails.last.subject).to eq('New browser policy reports / 1 new source')
    expect(body).to include('https://cdn.example.net', 'script-src-elem', 'https://www.example.org/tickets/productions')
    expect(mails.last.attachments['reports.txt'].decoded.lines.size).to eq(2)

    report(tuesday + 1.hour)
    run(tuesday + 1.day)
    expect(mails.size).to eq(1)
  end

  it 'emails only the new source when a known one is reported again' do
    report(tuesday - 1.hour)
    run(tuesday)
    report(tuesday + 1.hour)
    report(tuesday + 1.hour, source: 'https://new.example.net')
    run(tuesday + 1.day)

    expect(mails.size).to eq(2)
    expect(body).to include('https://new.example.net')
    expect(body).not_to include('https://cdn.example.net')
  end

  it 'sends nothing without reports, and leaves rate limits for Monday' do
    limit_notice(tuesday - 1.hour)
    run(tuesday)

    expect(mails).to be_empty
  end

  it 'summarises the week on Monday: known and new sources and the rate limits' do
    monday = tuesday + 6.days
    report(tuesday - 1.hour)
    run(tuesday)
    report(tuesday + 1.day)
    report(monday - 1.hour, source: 'https://new.example.net')
    2.times { limit_notice(tuesday + 2.days) }
    run(monday)

    expect(mails.last.subject).to eq('Weekly browser policy summary / 1 new source')
    expect(body).to include('https://cdn.example.net', 'https://new.example.net', 'scanner/ip', '203.0.113.7',
                            '3,000 in 5 min', 'Logged only')
    expect(mails.last.attachments['reports.txt'].decoded).to include('scanner/ip')
  end

  it 'sends a Monday summary for rate limits alone, and none for an empty week' do
    monday = tuesday + 6.days
    limit_notice(monday - 1.day, refused: true)
    run(monday)
    expect(body).to include('Refused')

    run(monday + 7.days)
    expect(mails.size).to eq(1)
  end

  it 'escapes what a report says' do
    report(tuesday - 1.hour, source: '<img src=x onerror=alert(1)>')
    run(tuesday)

    expect(body).to include('&lt;img src=x')
    expect(body).not_to include('<img src=x')
  end

  it 'keeps an unsent report for the next run' do
    report(tuesday - 1.hour)
    allow(NotificationMailer).to receive(:notice_digest).and_raise(IOError)
    expect { run(tuesday) }.to raise_error(IOError)
    allow(NotificationMailer).to receive(:notice_digest).and_call_original
    run(tuesday + 1.day)

    expect(mails.size).to eq(1)
  end

  it 'deletes files older than 30 days and leaves other files alone' do
    report(tuesday - 31.days)
    report(tuesday - 30.days)
    directory.join('notes.log').write('kept')
    run(tuesday)

    expect(directory.children.map { |path| path.basename.to_s })
      .to contain_exactly('notes.log', 'policy-reports-2026-12-20.log')
  end

  it 'skips a line that is not a notice' do
    report(tuesday - 1.hour)
    NoticeLog.path_for('policy-reports', tuesday.to_date).open('a') { |file| file.write("half a li\n[]\n{\"at\":5}\n") }
    run(tuesday)

    expect(mails.size).to eq(1)
  end
end
