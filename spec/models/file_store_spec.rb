require 'rails_helper'

RSpec.describe FileStore, type: :model do
  let(:notice) { FileStore::OPT_INS_UNREADABLE_NOTICE }

  describe '#opt_ins_notice and #notes_without_notice' do
    it 'give no notice and blank notes when there are no notes' do
      file = described_class.new(notes: nil)

      expect(file.opt_ins_notice).to be_nil
      expect(file.notes_without_notice).to eq('')
    end

    it 'give no notice and the notes unchanged when the notes have none' do
      file = described_class.new(notes: 'Audience cohort: SHOW - Attendees')

      expect(file.opt_ins_notice).to be_nil
      expect(file.notes_without_notice).to eq('Audience cohort: SHOW - Attendees')
    end

    it 'split the notice from the notes before it' do
      file = described_class.new(notes: "Audience cohort: SHOW - Attendees\n#{notice}")

      expect(file.opt_ins_notice).to eq(notice)
      expect(file.notes_without_notice).to eq('Audience cohort: SHOW - Attendees')
    end

    it 'give the notice and blank notes when the notice is all there is' do
      file = described_class.new(notes: notice)

      expect(file.opt_ins_notice).to eq(notice)
      expect(file.notes_without_notice).to eq('')
    end
  end
end
