require 'rails_helper'

RSpec.describe Admin::AnalysisHelper, type: :helper do
  describe '#cohort_export_cell' do
    let(:production) { FactoryBot.build_stubbed(:production) }
    let(:theaters) { [FactoryBot.build_stubbed(:theater)] }

    before do
      helper.instance_variable_set(:@target_production, production)
      helper.instance_variable_set(:@comparison_theaters, theaters)
      helper.instance_variable_set(:@results, { cohort_size: 40 })
    end

    it 'renders the count as a submit button element carrying the class and the confirm prompt' do
      doc = Nokogiri::HTML.fragment(helper.cohort_export_cell(12, segment_key: 'cohort'))

      form = doc.at_css('form.cohort-export-form')
      expect(form['action']).to eq(audience_export_admin_analysis_index_path)
      expect(doc.at_css('input[type="submit"]')).to be_nil
      button = form.at_css('button')
      expect(button['type']).to eq('submit')
      expect(button['class']).to eq('cohort-export-link')
      expect(button.text).to eq('12')
      expect(button['data-confirm']).to eq(helper.cohort_export_confirm_prompt(12, 'cohort', nil))
      expect(form.at_css('input[name="segment_key"]')['value']).to eq('cohort')
    end
  end
end
