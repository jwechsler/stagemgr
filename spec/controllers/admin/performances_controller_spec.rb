require 'rails_helper'
require Rails.root.join('spec/support/authorization_stub')

RSpec.describe Admin::PerformancesController, type: :controller do
  let(:theater) { FactoryBot.create(:theater) }
  let(:production) { FactoryBot.create(:production_with_reserved_seating, theater: theater) }
  let(:performance) { FactoryBot.create(:reserved_seating, production: production) }

  before do
    # A real box office user: the production is looked up among the ones the
    # user may read. Every authorize! is stubbed.
    allow(controller).to receive(:current_user).and_return(FactoryBot.create(:user, :box_office))
    stub_authorization
  end

  describe 'POST #release_held_seats' do
    context 'when there are held seats to release' do
      before do
        # Create some TEMPORARY seat assignments without orders
        performance.seat_assignments.take(3).each do |sa|
          sa.update!(status: SeatAssignment::TEMPORARY, order_uuid: nil)
        end
      end

      it 'releases the held seats' do
        expect(SeatAssignment).to receive(:release_temporary_holds_for_performance)
          .with(performance.id)
          .and_return(3)

        post :release_held_seats, params: {
          theater_id: theater.id,
          production_id: production.id,
          id: performance.id
        }
      end

      it 'sets a flash notice with the count' do
        post :release_held_seats, params: {
          theater_id: theater.id,
          production_id: production.id,
          id: performance.id
        }

        expect(flash[:notice]).to match(/Released \d+ held seat/)
      end

      it 'redirects to the performance show page' do
        post :release_held_seats, params: {
          theater_id: theater.id,
          production_id: production.id,
          id: performance.id
        }

        expect(response).to redirect_to(
          admin_theater_production_performance_path(theater, production, performance)
        )
      end
    end

    context 'when there are no held seats to release' do
      it 'sets a flash notice with zero count' do
        post :release_held_seats, params: {
          theater_id: theater.id,
          production_id: production.id,
          id: performance.id
        }

        expect(flash[:notice]).to match(/Released 0 held seats/)
      end
    end
  end

  describe 'PATCH #update' do
    # Reproduces the reported failure: copy pasted into the special feature box
    # carried byte-order marks the latin1 column rejected, so the update raised
    # Mysql2::Error: Incorrect string value: '\xEF\xBB\xBFBla...'
    def patch_markdown(markdown)
      patch :update, params: {
        theater_id: theater.id,
        production_id: production.id,
        id: performance.id,
        performance: {
          production_id: production.id,
          performance_code: performance.performance_code,
          status: performance.status,
          performance_date: performance.performance_date.to_s,
          performance_time: performance.performance_time.to_formatted_s(:hour_min),
          special_feature_display_markdown: markdown
        }
      }
    end

    it 'saves pasted copy containing byte-order marks' do
      pasted = '[1] Blackout Night: This performance is specifically dedicated to serving ' \
               "and celebrating ﻿Black-identifying theatergoers and the Black community at large."

      patch_markdown(pasted)

      expect(flash[:error]).to be_nil
      expect(performance.reload.special_feature_display_markdown)
        .to eq('[1] Blackout Night: This performance is specifically dedicated to serving ' \
               'and celebrating Black-identifying theatergoers and the Black community at large.')
    end

    it 'preserves legitimate typography' do
      typography = "Featuring “Hamlet” — a café favorite… £2.50"

      patch_markdown(typography)

      expect(performance.reload.special_feature_display_markdown).to eq(typography)
    end
  end
end
