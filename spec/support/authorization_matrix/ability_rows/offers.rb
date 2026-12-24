# Ability matrix rows. See spec/models/ability_matrix_spec.rb.
AuthorizationMatrix.ability 'Flex pass offers' do
  check :read, :offer_not_public, allow: %i[staff], deny: %i[anonymous producers]
  check :purchase, :offer_not_public, allow: %i[staff], deny: %i[anonymous producers]
  check :view_passes, :offer_only_a, allow: %i[staff], deny: %i[anonymous producers]
  check :view_passes, :offer_house, allow: %i[staff], deny: %i[anonymous producers]
  check :update, :offer_only_a, allow: %i[staff], deny: %i[anonymous producers]
  check :create, FlexPassOffer, allow: %i[staff], deny: %i[anonymous producers]
  check :bulk_update, FlexPassOffer, allow: %i[administrator], deny: %i[anonymous producers box_office]
  check :read, MembershipOffer, allow: %i[staff], deny: %i[anonymous producers]
  check :update, MembershipOffer, allow: %i[administrator], deny: %i[anonymous producers box_office]
  check :manage, Membership, allow: %i[staff], deny: %i[anonymous producers]
  check :manage, SpecialOffer, allow: %i[staff], deny: %i[anonymous producers]
end
