# Ability matrix rows. See spec/models/ability_matrix_spec.rb.
AuthorizationMatrix.ability 'Patrons' do
  check :read, :patron_order_a, allow: %i[producer_own producer_resident_own producer_multi staff], deny: %i[anonymous producer_other producer_default producer_copro]
  check :read, :patron_donor_a, allow: %i[producer_own producer_resident_own producer_multi staff], deny: %i[anonymous producer_other producer_default producer_copro]
  check :read, :patron_order_b, allow: %i[producer_other staff], deny: %i[anonymous producer_own producer_default producer_resident_own producer_multi producer_copro]
  check :read, :patron_order_default, allow: %i[producer_default staff], deny: %i[anonymous producer_own producer_other producer_resident_own producer_multi producer_copro]
  check :read, :patron_unrelated, allow: %i[staff], deny: %i[anonymous producers]
  check :read, :patron_pass_holder, allow: %i[staff], deny: %i[anonymous producers]
  check :autocomplete_address, Address, allow: %i[producers staff], deny: %i[anonymous]
  check :autocomplete_tag, Address, allow: %i[producers staff], deny: %i[anonymous]
  check :merge, Address, allow: %i[administrator], deny: %i[anonymous producers box_office]
  check :lgl_sync, Address, allow: %i[administrator], deny: %i[anonymous producers box_office]
  check :destroy, :patron_unrelated, deny: %i[everyone]
end
