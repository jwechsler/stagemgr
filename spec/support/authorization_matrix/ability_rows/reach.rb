# Ability matrix rows. See spec/models/ability_matrix_spec.rb.
AuthorizationMatrix.ability 'Records each persona reaches' do
  reach Production,
        staff: :all,
        anonymous: :none,
        producer_own: %i[production_a],
        producer_other: %i[production_b],
        producer_default: %i[production_default],
        producer_resident_own: %i[production_a production_resident],
        producer_multi: %i[production_a production_c],
        producer_copro: %i[production_copro]
  reach Theater,
        staff: :all,
        anonymous: :none,
        producer_own: %i[theater_a],
        producer_other: %i[theater_b],
        producer_default: %i[default_theater],
        producer_resident_own: %i[theater_a resident_theater],
        producer_multi: %i[theater_a theater_c],
        producer_copro: %i[copro_theater]
end
