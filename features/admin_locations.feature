Feature: Administer locations and their visit information
  In order to tell patrons what they need to know before they visit
  As an administrator, or a box office user for the visit information
  I want to manage locations and the visit information blocks each one sends

  Background:
    Given a sample theater exists

  Scenario: There is a 'Locations' menu link for administrators
    Given I am an Administrator
      And I am logged in
      And I go to the home page
     Then "Locations" should link to "the admin locations page"
      And I should see "Building"

  Scenario: Box office users get the Building menu with 'Locations' and 'Venues' links
    Given I am a box office user
      And I am logged in
      And I go to the home page
     Then "Locations" should link to "the admin locations page"
      And "Venues" should link to "the admin venues page"
      And I should see "Building"

  Scenario: Theater users get no 'Locations' menu link
    Given I am a theater user
      And I am logged in
      And I go to the home page
     Then I should not see a "Locations" link
      And I should not see "Building"

  Scenario: Administrators can create a location
    Given I am an Administrator
      And I am logged in
      And I go to the admin locations page
      And I follow "New Location"
      And I fill in "Name" with "Annex Building"
      And I fill in "Street address" with "100 Side Street"
      And I fill in "Pickup point" with "front desk"
      And I press "Create Location"
     Then I should see "Location was successfully created."
      And I should see "Annex Building"
      And I should see "100 Side Street"

  Scenario: Ticking home on another location moves home to it
    Given the home location is named "Main Building"
      And a location "Annex" exists with venues "Stage Two" and "Studio One"
      And I am an Administrator
      And I am logged in
      And I go to the admin location page for "Annex"
      And I follow "Edit location"
      And I check "This is our own building"
      And I press "Update Location"
     Then I should see "Location was successfully updated. Home location moved from Main Building to Annex."

  Scenario: Box office users see a location but get no 'Edit location' link
    Given a location "Annex" exists with venues "Stage Two" and "Studio One"
      And I am a box office user
      And I am logged in
      And I go to the admin location page for "Annex"
     Then I should see "Annex"
      And I should not see a "Edit location" link
     When I go to the admin locations page
     Then I should see "Annex"
      And I should not see a "New Location" link

  Scenario: Box office users can add a text block to a location
    Given a location "Annex" exists with venues "Stage Two" and "Studio One"
      And I am a box office user
      And I am logged in
      And I go to the admin location page for "Annex"
      And I follow "Add block"
      And I fill in "Title" with "Parking"
      And I fill in the visit block text with "Park in the **north** lot."
      And I press "Create Visit block"
     Then I should see "Block 'Parking' was added."
      And the visit blocks should be listed in the order "Parking"
      And the visit block "Parking" should apply to "All venues"

  Scenario: A block limited to one venue reaches only that venue
    Given a location "Annex" exists with venues "Stage Two" and "Studio One"
      And I am a box office user
      And I am logged in
      And I go to the admin location page for "Annex"
      And I follow "Add block"
      And I fill in "Title" with "Studio bar"
      And I fill in the visit block text with "The bar opens an hour early."
      And I choose "Only:"
      And I check "Studio One"
      And I press "Create Visit block"
     Then I should see "Block 'Studio bar' was added."
      And the visit block "Studio bar" should apply to "Studio One"
     When I go to the admin venue page for "Studio One"
     Then the venue page should list the visit blocks "Studio bar"
     When I go to the admin venue page for "Stage Two"
     Then I should not see "Studio bar"
      And I should see "No visit information applies to this venue yet."

  Scenario: Box office users can reorder blocks with the move buttons
    Given a location "Annex" exists with venues "Stage Two" and "Studio One"
      And the location "Annex" has visit blocks "Parking" and "Coat check"
      And I am a box office user
      And I am logged in
      And I go to the admin location page for "Annex"
     Then the visit blocks should be listed in the order "Parking, Coat check"
     When I press "Move up"
     Then I should see "Block 'Coat check' was moved up."
      And the visit blocks should be listed in the order "Coat check, Parking"
     When I press "Move down"
     Then I should see "Block 'Coat check' was moved down."
      And the visit blocks should be listed in the order "Parking, Coat check"

  Scenario: Box office users can edit a block
    Given a location "Annex" exists with venues "Stage Two" and "Studio One"
      And the location "Annex" has visit blocks "Parking" and "Coat check"
      And I am a box office user
      And I am logged in
      And I go to the admin location page for "Annex"
      And I follow "Edit" for the visit block "Parking"
      And I fill in "Title" with "Parking and transit"
      And I press "Update Visit block"
     Then I should see "Block 'Parking and transit' was updated."
      And the visit blocks should be listed in the order "Parking and transit, Coat check"

  Scenario: Box office users can preview the confirmation email for a location
    Given a location "Annex" exists with venues "Stage Two" and "Studio One"
      And the location "Annex" has visit blocks "Parking" and "Coat check"
      And I am a box office user
      And I am logged in
      And I go to the admin location page for "Annex"
      And I follow "Preview confirmation"
     Then I should see "About your visit to Annex"
      And I should see "Parking"
      And I should see "Some markdown about the visit."
