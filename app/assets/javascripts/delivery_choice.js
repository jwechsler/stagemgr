// Digital ticket or pickup, on the public and box office order forms
// (ticket_orders/_delivery_choice). While the order holds a ticket class that
// must be picked up at the box office, the digital radio is disabled, pickup
// is selected and a line says why. A courtesy only: TicketOrder switches such
// an order to pickup on save, whatever the form posts.
//
// The pickup-only classes come from the fieldset's data-pickup-only-classes
// ({ticket class id: class name}). Quantities are read from the form's
// ticket_line_items_attributes fields, whichever form built them: the general
// admission selects, the box office's ticket class rows, or the rows
// seat_assignment.js adds for reserved seats and add-ons. Those rows change by
// script without change events, so a MutationObserver re-checks after any
// change to the form's markup as well.
//
// On box office entry, picking a performance from the autocomplete preselects
// the delivery the server worked out for it (the item's digital_default,
// from Performance#box_office_digital_default?), unless staff have already
// chosen a radio by hand on this form. While a pickup-only class holds the
// digital radio disabled, the default is kept to restore when it is lifted.

(function($) {
  // "ticket_order[ticket_line_items_attributes][3][ticket_class_id]" -> the
  // field-name prefix of line item 3.
  var LINE_ITEM_CLASS_FIELD = /^(.*\[ticket_line_items_attributes\]\[[^\]]+\])\[ticket_class_id\]$/;

  // ["A"] -> "A"; ["A", "B"] -> "A and B"; ["A", "B", "C"] -> "A, B, and C",
  // as Rails' to_sentence joins them on the server-rendered form.
  function to_sentence(names) {
    if (names.length < 3) { return names.join(' and '); }
    return names.slice(0, -1).join(', ') + ', and ' + names[names.length - 1];
  }

  function field_value($form, name) {
    return $form.find('[name="' + name + '"]').val();
  }

  // Names of the pickup-only classes with a quantity above zero on the form.
  function pickup_only_names($form, pickupOnly) {
    var names = [];
    $form.find('input[name$="[ticket_class_id]"]').each(function() {
      var match = LINE_ITEM_CLASS_FIELD.exec(this.name);
      var name = pickupOnly[String($(this).val())];
      if (!match || !name || names.indexOf(name) >= 0) { return; }

      var count = parseInt(field_value($form, match[1] + '[ticket_count]'), 10);
      var destroy = field_value($form, match[1] + '[_destroy]');
      if (count > 0 && destroy !== '1' && destroy !== 'true') { names.push(name); }
    });
    return names;
  }

  function apply_delivery_choice($choice) {
    var $form = $choice.closest('form');
    var $digital = $choice.find('.delivery-choice__digital');
    var $pickup = $choice.find('.delivery-choice__pickup');
    var $notice = $choice.find('.delivery-choice__pickup-notice');
    var names = pickup_only_names($form, $choice.data('pickup-only-classes') || {});

    if (names.length > 0) {
      if (!$digital.prop('disabled')) { $choice.data('was-digital', $digital.prop('checked')); }
      $digital.prop('disabled', true);
      $pickup.prop('checked', true);
      var text = to_sentence(names) + $notice.data('suffix');
      // Writing only a changed text keeps the observer from looping.
      if ($notice.text() !== text) { $notice.text(text); }
      $notice.removeClass('hide');
    } else if ($digital.prop('disabled')) {
      $digital.prop('disabled', false);
      // Give back the digital choice the pickup-only class took away.
      if ($choice.data('was-digital')) { $digital.prop('checked', true); }
      $notice.addClass('hide');
    }
  }

  function apply_performance_default($choice, item) {
    if ($choice.data('chosen-by-hand') || !item || typeof item.digital_default !== 'boolean') { return; }

    var $digital = $choice.find('.delivery-choice__digital');
    if ($digital.prop('disabled')) {
      $choice.data('was-digital', item.digital_default);
      return;
    }
    $digital.prop('checked', item.digital_default);
    $choice.find('.delivery-choice__pickup').prop('checked', !item.digital_default);
  }

  function watch_performance_choice($choice) {
    var $form = $choice.closest('form');
    // Setting checked from script fires no change event, so any change here
    // is staff choosing by hand.
    $choice.on('change', 'input[type="radio"]', function() { $choice.data('chosen-by-hand', true); });
    $form.on('railsAutocomplete.select', 'input[name$="[performance_code]"]', function(event, ui) {
      apply_performance_default($choice, ui && ui.item);
    });
  }

  function watch_delivery_choice($choice) {
    var $form = $choice.closest('form');
    var pending = false;
    var schedule = function() {
      if (pending) { return; }
      pending = true;
      setTimeout(function() {
        pending = false;
        apply_delivery_choice($choice);
      }, 0);
    };

    $form.on('change input', schedule);
    if (window.MutationObserver && $form.length > 0) {
      new MutationObserver(schedule).observe($form[0], { childList: true, subtree: true });
    }
    watch_performance_choice($choice);
    apply_delivery_choice($choice);
  }

  $(document).ready(function() {
    // A choice without data-pickup-only-classes is not live (the order
    // page's notes form): leave its server-rendered state alone.
    $('.delivery-choice[data-pickup-only-classes]').each(function() { watch_delivery_choice($(this)); });
  });
})(jQuery);
