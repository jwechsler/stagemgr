// Location page "Preview confirmation" / "Preview reminder"
// (admin/locations/_email_preview): the links open the preview in a new tab
// without JavaScript; here they open it in a reveal instead, in a sandboxed
// iframe for the chosen venue. Closing the reveal unloads the iframe. The
// digital-ticket links (data-email-preview-digital) show only while the chosen
// venue offers digital tickets (its data-digital-tickets).
(function() {
  var TITLES = { confirmation: 'Confirmation email', reminder: 'Reminder email' };
  var DIGITAL_TITLES = { confirmation: 'Digital ticket confirmation email', reminder: 'Digital ticket reminder email' };

  function chosenVenue(section) {
    var field = section.querySelector('[data-email-preview-venue]');
    if (!field) { return { id: '', name: '' }; }
    if (field.tagName === 'SELECT') {
      return { id: field.value, name: field.options[field.selectedIndex].text };
    }
    return { id: field.value, name: field.getAttribute('data-venue-name') || '' };
  }

  function isDigital(link) {
    return link.hasAttribute('data-email-preview-digital');
  }

  function previewUrl(link, kind, venueId) {
    var params = new URLSearchParams({ kind: kind, venue_id: venueId });
    if (isDigital(link)) { params.set('digital', '1'); }
    return link.getAttribute('data-email-preview-url') + '?' + params.toString();
  }

  $(document).on('click', '[data-email-preview-link]', function(event) {
    var modal = $('#email-preview-modal');
    if (!modal.length) { return; }
    event.preventDefault();

    var link = this;
    var kind = link.getAttribute('data-email-preview-kind');
    var venue = chosenVenue(link.closest('[data-email-preview]'));
    var title = (isDigital(link) ? DIGITAL_TITLES : TITLES)[kind] || 'Email';
    var frame = modal.find('[data-email-preview-frame]');

    modal.find('#email-preview-title').text(venue.name ? title + ' · ' + venue.name : title);
    frame.attr('title', title + ' preview');
    frame.attr('src', previewUrl(link, kind, venue.id));
    modal.foundation('open');
  });

  // Keep the no-JavaScript href on the chosen venue too (middle-click, new tab),
  // and offer the digital-ticket previews only where the venue has them.
  $(document).on('change', 'select[data-email-preview-venue]', function() {
    var section = this.closest('[data-email-preview]');
    var venueId = this.value;
    var offersDigital = this.options[this.selectedIndex].getAttribute('data-digital-tickets') === 'true';
    $(section).find('[data-email-preview-link]').each(function() {
      this.href = previewUrl(this, this.getAttribute('data-email-preview-kind'), venueId);
      if (isDigital(this)) { $(this).toggleClass('hide', !offersDigital); }
    });
  });

  $(document).on('closed.zf.reveal', '#email-preview-modal', function() {
    $(this).find('[data-email-preview-frame]').removeAttr('src');
  });
})();
