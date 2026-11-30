require 'rails_helper'

# The seat rules live once, in _seat_map.scss, shared by the admin
# (application.scss) and public (frontend.css) stylesheets. They used to be
# copied into each file and drifted; this guards that both still pull in the
# shared file and neither grows a seat rule of its own again.
RSpec.describe 'shared seat map stylesheet' do
  def stylesheet(name)
    Rails.root.join('app/assets/stylesheets', name).read
  end

  it 'exists as the one home of the seat rules' do
    expect(stylesheet('_seat_map.scss')).to match(/^\.seat\.available\s*\{/)
  end

  it 'is imported by application.scss' do
    expect(stylesheet('application.scss')).to match(/^\s*@import\s+['"]seat_map['"];/)
  end

  it 'is required by frontend.css' do
    expect(stylesheet('frontend.css')).to match(/^\s*\*=\s*require\s+_seat_map\s*$/)
  end

  %w[application.scss frontend.css].each do |name|
    it "leaves no .seat.available rule of its own in #{name}" do
      expect(stylesheet(name)).not_to match(/\.seat\.available\b/)
    end
  end

  it 'reaches the compiled frontend.css' do
    asset = Rails.application.assets['frontend.css']
    raise 'Sprockets cannot find frontend.css' if asset.nil?

    expect(asset.to_s).to include('.seat-legend__list')
  end
end
