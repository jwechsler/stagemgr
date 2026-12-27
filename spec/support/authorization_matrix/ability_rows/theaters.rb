# Ability matrix rows. See spec/models/ability_matrix_spec.rb.
AuthorizationMatrix.ability 'Theaters' do
  check :read, :theater_a, allow: %i[producer_own producer_resident_own producer_multi staff], deny: %i[anonymous producer_other producer_default producer_copro]
  check :read, :theater_b, allow: %i[producer_other staff], deny: %i[anonymous producer_own producer_default producer_resident_own producer_multi producer_copro]
  check :read, :theater_c, allow: %i[producer_multi staff], deny: %i[anonymous producer_own producer_other producer_default producer_resident_own producer_copro]
  check :read, :default_theater, allow: %i[producer_default staff], deny: %i[anonymous producer_own producer_other producer_resident_own producer_multi producer_copro]
  check :read, :resident_theater, allow: %i[producer_resident_own staff], deny: %i[anonymous producer_own producer_other producer_default producer_multi producer_copro]
  check :read, :copro_theater, allow: %i[producer_copro staff], deny: %i[anonymous producer_own producer_other producer_default producer_resident_own producer_multi]
  check :update, :theater_a, allow: %i[staff], deny: %i[anonymous producers]
  check :update, :theater_b, allow: %i[staff], deny: %i[anonymous producers]
  check :update, :default_theater, allow: %i[staff], deny: %i[anonymous producers]
  check :destroy, :theater_a, allow: %i[administrator], deny: %i[anonymous producers box_office]
  check :destroy, :theater_b, allow: %i[administrator], deny: %i[anonymous producers box_office]
  check :destroy, :default_theater, allow: %i[administrator], deny: %i[anonymous producers box_office]
  check :create, Theater, allow: %i[staff], deny: %i[anonymous producers]
end
