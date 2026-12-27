require 'rails_helper'

# The list of a user's files on the Reports page and on the Imports page.
RSpec.describe 'file_stores/_current_files', type: :view do
  let(:user) { FactoryBot.create(:user) }

  def stored_file(notes, worker: FileStore::REPORT)
    FileStore.create!(user: user, worker: worker, notes: notes).tap do |file|
      file.datafile.attach(io: StringIO.new("name\nPat\n"), filename: 'attendees.csv', content_type: 'text/csv')
    end
  end

  def render_files(*files)
    render partial: 'file_stores/current_files', locals: { file_stores: files }
    Capybara.string(rendered)
  end

  it 'shows the notice as a warning under the file link, and the notes without it' do
    file = stored_file("Attendees\n#{FileStore::OPT_INS_UNREADABLE_NOTICE}")
    cells = render_files(file).all('tbody td')

    expect(cells[1]).to have_link('attendees.csv', href: /#{file.id}/)
    expect(cells[1]).to have_css('a + .callout.warning', text: FileStore::OPT_INS_UNREADABLE_NOTICE)
    expect(cells[3].text.strip).to eq('Attendees')
  end

  it 'shows no warning for a generated report or an import without the notice' do
    page = render_files(stored_file('Attendees'), stored_file(nil, worker: FileStore::IMPORT))

    expect(page).to have_link('attendees.csv', count: 2)
    expect(page).to have_no_css('.callout')
    expect(page.all('tbody td')[3].text.strip).to eq('Attendees')
  end

  it 'warns only about the file that carries the notice' do
    page = render_files(stored_file('Attendees'), stored_file("Report\n#{FileStore::OPT_INS_UNREADABLE_NOTICE}"))

    expect(page.all('tbody tr').map { |row| row.has_css?('.callout.warning') }).to eq([false, true])
  end

  it 'prints markup in the notice and in the notes as text' do
    stub_const('FileStore::OPT_INS_UNREADABLE_NOTICE', 'MyEmma <b>down</b>')
    page = render_files(stored_file("<i>Attendees</i>\nMyEmma <b>down</b>"))

    expect(page).to have_css('.callout.warning', text: 'MyEmma <b>down</b>')
    expect(page).to have_css('td', text: '<i>Attendees</i>')
    expect(page).to have_no_css('b, i')
  end

  it 'shows no table when there are no files' do
    expect(render_files).to have_no_css('table')
  end
end
