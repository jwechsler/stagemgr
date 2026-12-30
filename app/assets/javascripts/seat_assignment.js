//= require seat_map

// Class that hides the wheelchair block in the ticket-class dialog.
var WHEELCHAIR_OPTION_HIDDEN = 'wheelchair-option--hidden'

function count_assigned() {
  count = 0
  $("#seatingmap area").each(function () {
    if ($(this).data('status') == 'assigned') {
      count = count + 1
    }
  });
  return count;
}

function performance_id(perf_id) {

  if (perf_id === undefined) {
    perf_id = $("#performance_id").val()
  } else {
    $("#performance_id").val(perf_id)
  }
  return perf_id
}

function reserve_url() {
  return $('#seating-config').data('reserve-url').replace('-~-',$("#performance_id").val())
}

function release_url() {
  return $('#seating-config').data('release-url').replace('-~-',$("#performance_id").val())
}

function seat_assignments_url() {
  return $('#seating-config').data('seat-assignments-url').replace('-~-',$("#performance_id").val()) + "?ticket_order_uuid=" + ticket_order_id()
}

function ticket_classes_url() {
  return $('#seating-config').data('ticket-classes-url').replace('-~-',$("#performance_id").val())
}

function release_temporary_holds_url() {
  return $('#seating-config').data('release-temporary-url')
}

function release_temporary_holds_by_uuid(uuid, perf_id) {
  console.log("releasing for all but " + performance_id(perf_id))
  $.post( release_temporary_holds_url(),
    { 'order_uuid': uuid,
      'cart_token': seat_cart_token(),
      'exclude_performance_id': performance_id(perf_id)
    }, function( response, status ) {
      console.log ("temporary hold release = " + response['status'])
    });
}

// Zoned pricing: only offer ticket classes whose zone_id matches the seat's
// zone (or the "*" wildcard). Mirrors the server-side rule in
// ZoneMatchable.match? — the server rejects anything this filter would hide.
function filter_ticket_selector_by_zone(seatZone) {
  var anyVisible = false;
  $("#ticket-selector > .grid-x").each(function() {
    var zoneId = String($(this).data('zone-id') || '*');
    var matches = (zoneId === '*') || (zoneId === seatZone);
    $(this).toggle(matches);
    if (matches) { anyVisible = true; }
  });
  $("#no-ticket-classes-message").toggle(!anyVisible);
}

function initialize_seating_assignment() {

  // Namespaced and unbound first: this runs again whenever
  // update_ticketing_panel reloads the seatmap, and must not stack handlers.
  $('#seatingmap circle').off('click.seatAssignment')
  $('#seatingmap circle').on('click.seatAssignment', function(e) {
    e.preventDefault();
    // var data = $('#seatingmap').data('maphilight') || {};
    // data.alwaysOn = true;
    console.log("assignment_id on click = " + $(this).data('assignment-id'));
    e_reference = '[data-assignment-id=' + $(this).data('assignment-id') + ']'

    starting_status = String($(this).data('status'));
    console.log("starting status is " + starting_status)

    data_key = $(this).data('key')
    var clicked_id = $(this).data('assignment-id')
    // A request for this seat is still in flight: ignore the repeat click.
    if (is_seat_pending(clicked_id)) { return; }
    switch (starting_status) {
      case "available":
        $("#seat-location").text($(this).data('location'));
        var accessible = $(this).data('accessible')
        // Show the wheelchair block only for a seat that can take a wheelchair.
        $("#accessible").toggleClass(WHEELCHAIR_OPTION_HIDDEN, !accessible)
        // The choice never carries over from the previous seat.
        $("#convert-accessible-none").prop('checked', true)

        $("#ticket-modal").data('assignment-id', $( this ).data('assignment-id'));
        filter_ticket_selector_by_zone(String($(this).data('zone') || ''));
        $('#ticket-modal').foundation('open');
        break;
      case "assigned":
        var release_performance_id = $("#performance_id").val()
        mark_seat_pending(clicked_id)
        $.post( release_url(),
          { 'id': clicked_id,
             'order_uuid': ticket_order_id(),
             'cart_token': seat_cart_token()
          }, function( response, status ) {
            // The seatmap was swapped for another performance meanwhile.
            if (release_performance_id !== $("#performance_id").val()) { return; }
            e_reference = '[data-assignment-id='+response['id']+']'

            if (response['status'] == 'available') {
              ticket_class_id = response['ticket_class_id']
              data_key = response['id'] + ',' + response['status']

              update_seating_attributes(e_reference, response['status'])
              update_unavailable_seats(response['unavailable']);

              if (is_reserved_seating_mode()) {
                // Remove the per-seat row for this SeatAssignment.
                var $row = $('#ticket-display .ticket_line_item[data-seat-assignment-id="' + response['id'] + '"]')
                $row.remove()
                // Rebuild the seatlocations label from remaining SEAT rows only —
                // non-seat ticket rows carry no seat and must not leak their
                // class name into the label.
                var remaining = []
                $('#ticket-display .ticket_line_item[data-seat-assignment-id]').each(function() {
                  var label = $(this).find('.cell.small-6').text().split(' / ')[0]
                  if (label) remaining.push(label.trim())
                })
                $("#seatlocations").text(remaining.join(", "))
              } else {
                current_count = $("#ticket_class_qty_display_"+ticket_class_id).text()
                if (current_count===undefined) {
                  current_count = 0
                } else  {
                  current_count = Number(current_count) - 1
                }
                $(".ticket_class_count_"+ticket_class_id).val(current_count);
                $("#ticket_class_qty_display_"+ticket_class_id).text(current_count);
                if (current_count <= 0 && typeof hide_ticket_class_row === "function") { hide_ticket_class_row(ticket_class_id); }
                c_locations = $("#seatlocations").text().trim()
                new_seat = $(e_reference).data('location')
                c_locations = c_locations.replace(',' + new_seat, '')
                c_locations = c_locations.replace(new_seat, '')

                if (c_locations[0]==',') {
                  c_locations = c_locations.substr(1)
                }
                $("#seatlocations").text(c_locations)
              }

              calculate_ticket_totals();
              set_button_state_for_autocompletes();

            }

          })
          .fail(seat_request_failed)
          .always(function() { clear_seat_pending(clicked_id) });
          break;
    };

  });
  $(".ticket-class-select-button").off("click");
  $(".ticket-class-select-button").click(function() {
    var ticket_class_id = $(this).data("ticket-class")
    var ticket_type = $(this).data("ticket-type")
    var price_override = ""
    if (ticket_type === "Donation") {
      var priceInput = $(this).closest(".grid-x").find(".donation-price-override")
      if (priceInput.length > 0) {
        price_override = priceInput.val()
      }
    }

    // Consume the modal's seat so a second click on a class button (a double
    // click lands before the modal finishes closing) sends no second reserve.
    var $modal = $('#ticket-modal')
    var assignment_id = $modal.data('assignment-id')
    // Read before the modal closes; test the class, not :visible.
    var accessible_setting = $("#accessible").hasClass(WHEELCHAIR_OPTION_HIDDEN) ? "" : ($("input[name='convert-accessible']:checked").val() || "")
    $modal.data('assignment-id', 'none')
    $modal.foundation('close');
    if (assignment_id == null || assignment_id === 'none' || is_seat_pending(assignment_id)) { return; }
    mark_seat_pending(assignment_id)
    var reserve_performance_id = $("#performance_id").val()
    $.post( reserve_url(),
      { 'id': assignment_id,
         'order_uuid': ticket_order_id(),
         'cart_token': seat_cart_token(),
         'ticket_class_id': ticket_class_id,
         'accessible':accessible_setting,
         'price_override': price_override
      }, function( response, status ) {
        // The seatmap was swapped for another performance meanwhile.
        if (reserve_performance_id !== $("#performance_id").val()) { return; }
        e_reference = '[data-assignment-id='+response['id']+']'
        data_key = response['id']+','+response['status']
        update_unavailable_seats(response['unavailable']);
        console.log("result = " + response['status'])
        if (response['status'] == 'unavailable') {
          revealAlert("Sorry, that seat is no longer available")
        } else if (response['status'] == 'assigned') {
          if (is_reserved_seating_mode()) {
            var tcInfo = find_ticket_class_info(ticket_class_id) || {}
            var row = build_reserved_seat_row({
              seat_assignment_id: response['id'],
              seat_label: response['seat_label'] || $(e_reference).data('location'),
              ticket_class_id: ticket_class_id,
              ticket_class_name: tcInfo['class_name'],
              ticket_price: tcInfo['raw_ticket_price'],
              price_override: response['price_override'],
              ticket_line_item_id: response['ticket_line_item_id'] || null
            })
            // Idempotent: a row for this seat already exists (a repeated
            // reserve for the same seat) -> replace it, don't add a second.
            var $existing = $('#ticket-display .ticket_line_item[data-seat-assignment-id="' + response['id'] + '"]')
            if ($existing.length > 0) {
              $existing.first().replaceWith(row)
              $existing.slice(1).remove()
            } else {
              $("#ticket-display").append(row)
              c_locations = $("#seatlocations").text().trim()
              if (c_locations != '') { c_locations = c_locations + ', ' }
              $("#seatlocations").text(c_locations + ($(e_reference).data('location') || ''))
            }
          } else {
            current_count = $("#ticket_class_qty_display_"+ticket_class_id).text()
            if (current_count===undefined) { current_count = "0" }
            current_count = Number(current_count) + 1
            $(".ticket_class_count_"+ticket_class_id).val(current_count);
            $("#ticket_class_qty_display_"+ticket_class_id).text(current_count);
            if (typeof show_ticket_class_row === "function") { show_ticket_class_row(ticket_class_id); }
            if (response['price_override']) {
              var priceSpan = document.querySelector('.ticket_line_item[data-ticket-class-id="' + ticket_class_id + '"] .ticket_price')
              if (priceSpan) { priceSpan.textContent = format_currency(response['price_override']); }
            }
            c_locations = $("#seatlocations").text().trim()
            if (c_locations != '') { c_locations = c_locations + ',' }
            $("#seatlocations").text(c_locations + $(e_reference).data('location'))
          }
          calculate_ticket_totals();
          set_button_state_for_autocompletes();

          update_seating_attributes(e_reference, response['status'])
        } else {
          $( e_reference ).mapster('deselect')
        }
      })
      .fail(seat_request_failed)
      .always(function() { clear_seat_pending(assignment_id) });

  });
}

function format_currency(value) {
  var n = Number(value)
  if (isNaN(n)) { return value }
  return "$" + n.toFixed(2)
}

function create_column(size, text_content = "", additionalContent = null) {
  col = document.createElement("div")
  col.setAttribute("class","cell small-" + size)
  col.appendChild(document.createTextNode(text_content))
  if (!(additionalContent == null)) {
    col.appendChild(additionalContent)
  }
  return col
}

function get_ticket_classes() {
  tc_data = ""
  $.ajax({
    url: ticket_classes_url(),
    dataType: 'json',
    async: false,
    data: tc_data,
    success: function(data) {
      var line_items = [];
      tc_data = JSON.stringify(data)
      $("#ticket-items").data('line-items',tc_data)
    }
  });
}

// Reflect the server's current "unavailable for this order" list on the
// seatmap so the fill color of every affected seat stays in sync with
// reality — not just the one the user clicked.
function update_unavailable_seats(unavailable_ids) {
  if (!unavailable_ids) return
  $.each(unavailable_ids, function(_idx, value) {
    var ref = '[data-assignment-id=' + value + ']'
    var $el = $(ref)
    if ($el.length === 0) return
    var current = $el.data('status')
    if (current !== 'unavailable') {
      update_seating_attributes(ref, 'unavailable')
    }
    var unavail_key = value + ',unavailable'
    $el.attr('data-key', unavail_key).data('key', unavail_key)
  })
  // Any previously-unavailable seat the server no longer reports is now
  // available again (e.g., after we released one of our own holds).
  var current_unavailable = unavailable_ids.map(String)
  $('#seatingmap circle[data-status="unavailable"]').each(function() {
    var id = String($(this).data('assignment-id'))
    if (current_unavailable.indexOf(id) === -1) {
      var ref = '[data-assignment-id=' + id + ']'
      update_seating_attributes(ref, 'available')
      var key = id + ',available'
      $(this).attr('data-key', key).data('key', key)
    }
  })
}

function is_reserved_seating_mode() {
  // A rendered seatmap with seat circles is the authoritative signal that
  // we're in reserved-seating mode. The admin "new for production" flow
  // renders #ticket-line-item-merge before a performance (and therefore
  // before the seatmap) is selected, so attribute-based detection on that
  // element can't be relied on here.
  if (document.querySelectorAll('#seatingmap circle').length > 0) return true
  var el = document.getElementById("ticket-line-item-merge")
  return !!(el && el.hasAttribute("data-reserved-seating"))
}

function find_ticket_class_info(ticket_class_id) {
  var data = $("#ticket-items").data("line-items")
  if (!data) return null
  var parsed = typeof data === "string" ? $.parseJSON(data) : data
  var hit = null
  $.each(parsed, function(_k, v) { if (String(v.id) === String(ticket_class_id)) { hit = v } })
  return hit
}

function build_reserved_seat_row(seatInfo, index) {
  // seatInfo: { seat_assignment_id, seat_label, ticket_class_id, ticket_class_name,
  //             ticket_price, price_override, ticket_line_item_id }
  var saId = seatInfo.seat_assignment_id
  // Rails strong parameters silently drops nested-attributes keys that aren't
  // integer-shaped, so key each TLI group by the numeric SeatAssignment id.
  var key = String(saId)
  var row = document.createElement("div")
  row.setAttribute("class", "grid-x grid-padding-x ticket_line_item line_item")
  row.setAttribute("data-ticket-class-id", seatInfo.ticket_class_id)
  row.setAttribute("data-seat-assignment-id", saId)

  function hidden(nameKey, value) {
    var i = document.createElement("input")
    i.setAttribute("type", "hidden")
    i.setAttribute("name", "ticket_order[ticket_line_items_attributes][" + key + "][" + nameKey + "]")
    i.value = value == null ? "" : value
    return i
  }
  if (seatInfo.ticket_line_item_id) { row.appendChild(hidden("id", seatInfo.ticket_line_item_id)) }
  row.appendChild(hidden("ticket_class_id", seatInfo.ticket_class_id))
  row.appendChild(hidden("ticket_count", 1))
  row.appendChild(hidden("seat_assignment_id", saId))
  if (seatInfo.price_override != null && seatInfo.price_override !== "") {
    row.appendChild(hidden("price_override", seatInfo.price_override))
  }

  var label = seatInfo.seat_label ? (seatInfo.seat_label + " / ") : ""
  row.appendChild(create_column("6", label + (seatInfo.ticket_class_name || "")))

  var qtyCol = create_column("2", "")
  qtyCol.style.textAlign = "right"
  var qty = document.createElement("span")
  qty.setAttribute("class", "ticket_count right")
  qty.appendChild(document.createTextNode("1"))
  qtyCol.appendChild(qty)
  row.appendChild(qtyCol)

  var priceCol = create_column("3", "")
  priceCol.style.textAlign = "right"
  var price = document.createElement("span")
  price.setAttribute("class", "ticket_price right")
  var effective = (seatInfo.price_override != null && seatInfo.price_override !== "") ? seatInfo.price_override : seatInfo.ticket_price
  price.appendChild(document.createTextNode(format_currency(effective)))
  priceCol.appendChild(price)
  row.appendChild(priceCol)

  var actionCol = create_column("1", "")
  var remove = document.createElement("a")
  remove.setAttribute("href", "#")
  remove.setAttribute("class", "remove-reserved-seat")
  remove.setAttribute("data-seat-assignment-id", saId)
  remove.appendChild(document.createTextNode("✕"))
  actionCol.appendChild(remove)
  row.appendChild(actionCol)

  return row
}

// Non-seat tickets (holds_seats=false): plain nested-attribute rows in the
// unified #ticket-display list. They never touch the reserve/release ajax
// endpoints — the form submit persists them.

function next_non_seat_key() {
  // Newly added rows get keys in the 2e9+ range; rows rebuilt from persisted
  // TLIs use 1e9 + tli.id (see populate_non_seat_ticket_rows). Both ranges are
  // integer-shaped (required by strong params) and disjoint from the raw
  // SeatAssignment ids that key seat rows.
  window.__non_seat_row_seq = (window.__non_seat_row_seq || 0) + 1
  return 2000000000 + window.__non_seat_row_seq
}

function build_non_seat_ticket_row(info) {
  // info: { key, ticket_class_id, ticket_class_name, ticket_price,
  //         price_override, ticket_line_item_id, ticket_count }
  var key = String(info.key)
  var count = info.ticket_count == null ? 1 : info.ticket_count
  var row = document.createElement("div")
  row.setAttribute("class", "grid-x grid-padding-x ticket_line_item line_item non-seat-ticket")
  row.setAttribute("data-ticket-class-id", info.ticket_class_id)
  row.setAttribute("data-non-seat", "true")

  function hidden(nameKey, value) {
    var i = document.createElement("input")
    i.setAttribute("type", "hidden")
    i.setAttribute("name", "ticket_order[ticket_line_items_attributes][" + key + "][" + nameKey + "]")
    i.setAttribute("data-attr", nameKey)
    i.value = value == null ? "" : value
    return i
  }
  if (info.ticket_line_item_id) { row.appendChild(hidden("id", info.ticket_line_item_id)) }
  row.appendChild(hidden("ticket_class_id", info.ticket_class_id))
  row.appendChild(hidden("ticket_count", count))
  if (info.price_override != null && info.price_override !== "") {
    row.appendChild(hidden("price_override", info.price_override))
  }

  row.appendChild(create_column("6", info.ticket_class_name || ""))

  var qtyCol = create_column("2", "")
  qtyCol.style.textAlign = "right"
  var qty = document.createElement("span")
  qty.setAttribute("class", "ticket_count right")
  qty.appendChild(document.createTextNode(String(count)))
  qtyCol.appendChild(qty)
  row.appendChild(qtyCol)

  var priceCol = create_column("3", "")
  priceCol.style.textAlign = "right"
  var price = document.createElement("span")
  price.setAttribute("class", "ticket_price right")
  var effective = (info.price_override != null && info.price_override !== "") ? info.price_override : info.ticket_price
  price.appendChild(document.createTextNode(format_currency(effective)))
  priceCol.appendChild(price)
  row.appendChild(priceCol)

  var actionCol = create_column("1", "")
  var remove = document.createElement("a")
  remove.setAttribute("href", "#")
  remove.setAttribute("class", "remove-non-seat-ticket")
  remove.appendChild(document.createTextNode("✕"))
  actionCol.appendChild(remove)
  row.appendChild(actionCol)

  return row
}

function add_non_seat_ticket(ticket_class_id, price_override) {
  var tcInfo = find_ticket_class_info(ticket_class_id) || {}
  var pickerRow = $('#non-seat-ticket-rows > .grid-x[data-ticket-class-id="' + ticket_class_id + '"]')
  var row = build_non_seat_ticket_row({
    key: next_non_seat_key(),
    ticket_class_id: ticket_class_id,
    ticket_class_name: tcInfo['class_name'] || pickerRow.find('.cell.small-6').text().trim(),
    ticket_price: tcInfo['raw_ticket_price'] != null ? tcInfo['raw_ticket_price'] : pickerRow.find('span.ticket_price').text().replace(/^\$/g, ''),
    price_override: price_override
  })
  $("#ticket-display").append(row)
  calculate_ticket_totals();
  set_button_state_for_autocompletes();
}

function initialize_non_seat_picker() {
  $(document).off("click.addNonSeat", ".non-seat-add-button");
  $(document).on("click.addNonSeat", ".non-seat-add-button", function(e) {
    e.preventDefault();
    var ticket_class_id = $(this).data("ticket-class")
    var ticket_type = $(this).data("ticket-type")
    var price_override = ""
    if (ticket_type === "Donation") {
      var priceInput = $(this).closest(".grid-x").find(".donation-price-override")
      if (priceInput.length > 0) { price_override = priceInput.val() }
    }
    add_non_seat_ticket(ticket_class_id, price_override)
  });

  $(document).off("click.removeNonSeat", ".remove-non-seat-ticket");
  $(document).on("click.removeNonSeat", ".remove-non-seat-ticket", function(e) {
    e.preventDefault();
    var $row = $(this).closest(".ticket_line_item")
    if ($row.find('input[data-attr="id"]').length > 0) {
      // Persisted TLI: removing the node would silently keep the record.
      // Flag it for nested-attributes destruction and zero it out of totals.
      var key = $row.find('input[data-attr="id"]').attr("name").match(/\[(\d+)\]\[id\]$/)[1]
      var destroy = document.createElement("input")
      destroy.setAttribute("type", "hidden")
      destroy.setAttribute("name", "ticket_order[ticket_line_items_attributes][" + key + "][_destroy]")
      destroy.value = "1"
      $row.append(destroy)
      $row.find('input[data-attr="ticket_count"]').val(0)
      $row.find('span.ticket_count').text("0")
      $row.hide()
    } else {
      $row.remove()
    }
    calculate_ticket_totals();
    set_button_state_for_autocompletes();
  });
}

// Rebuild the picker rows from the #ticket-items JSON — used when the admin
// order form switches performance (update_ticketing_panel). The public page
// keeps its server-rendered rows, which are already filtered to web-visible
// classes (same reasoning as populate_ticket_selector being skipped there).
function populate_non_seat_picker() {
  var container = $("#non-seat-ticket-rows")
  if (container.length === 0) return
  var data = $("#ticket-items").data('line-items')
  if (!data) return
  var parsed = typeof data === "string" ? $.parseJSON(data) : data
  container.empty()
  var any = false
  $.each(parsed, function(_key, val) {
    if (val['holds_seats']) { return; }
    any = true
    var row = document.createElement("div")
    row.setAttribute("class", "grid-x grid-padding-x" + (val['web_visible'] ? " front-facing" : ""))
    row.setAttribute("data-ticket-class-id", val['id'])
    row.setAttribute("data-ticket-type", val['ticket_type'] || "")
    var col = create_column("6", val['class_name'])
    if (val['purchase_page_annotation_html']) {
      var span = document.createElement('span')
      span.setAttribute("class", "ticket_class_annotation")
      span.innerHTML = val['purchase_page_annotation_html']
      col.appendChild(span)
    }
    row.appendChild(col)
    var price_col = create_column("3", "")
    if (val['ticket_type'] === "Donation") {
      var priceInput = document.createElement("input")
      priceInput.setAttribute("type", "number")
      priceInput.setAttribute("step", "0.01")
      priceInput.setAttribute("min", "0")
      priceInput.setAttribute("class", "donation-price-override")
      priceInput.setAttribute("value", val['raw_ticket_price'])
      priceInput.setAttribute("placeholder", val['ticket_price'])
      price_col.appendChild(priceInput)
    } else {
      var priceSpan = document.createElement("span")
      priceSpan.setAttribute("class", "ticket_price")
      priceSpan.appendChild(document.createTextNode(val['ticket_price']))
      price_col.appendChild(priceSpan)
    }
    row.appendChild(price_col)
    var button = document.createElement("a")
    button.setAttribute("class", "tiny non-seat-add-button button")
    button.setAttribute("href", "#")
    button.setAttribute("data-ticket-class", val['id'])
    button.setAttribute("data-ticket-type", val['ticket_type'] || "")
    button.appendChild(document.createTextNode('Add'))
    row.appendChild(create_column("3", "", button))
    container.append(row)
  })
  $("#non-seat-ticket-picker").toggle(any)
}

function populate_non_seat_ticket_rows() {
  $("#ticket-line-item-merge .non-seat-ticket-entry").each(function() {
    var $e = $(this)
    // Unsaved orders (public re-render after a validation error) have no TLI
    // id yet — fall back to a fresh 2e9-range key so rows never collide.
    var tliId = Number($e.data("ticket-line-item-id"))
    var row = build_non_seat_ticket_row({
      key: (tliId > 0) ? (1000000000 + tliId) : next_non_seat_key(),
      ticket_class_id: $e.data("ticket-class-id"),
      ticket_class_name: $e.data("ticket-class-name"),
      ticket_price: $e.data("ticket-price"),
      price_override: $e.data("price-override"),
      ticket_line_item_id: $e.data("ticket-line-item-id"),
      ticket_count: $e.data("ticket-count")
    })
    $("#ticket-display").append(row)
  })
}

function populate_reserved_seat_rows() {
  $("#ticket-display").empty()
  var locations = []
  $("#ticket-line-item-merge .reserved-seat-entry").each(function() {
    var $e = $(this)
    var row = build_reserved_seat_row({
      seat_assignment_id: $e.data("seat-assignment-id"),
      seat_label: $e.data("seat-label"),
      ticket_class_id: $e.data("ticket-class-id"),
      ticket_class_name: $e.data("ticket-class-name"),
      ticket_price: $e.data("ticket-price"),
      price_override: $e.data("price-override"),
      ticket_line_item_id: $e.data("ticket-line-item-id")
    })
    $("#ticket-display").append(row)
    if ($e.data("seat-label")) { locations.push($e.data("seat-label")) }
  })
  populate_non_seat_ticket_rows()
  $("#seatlocations").text(locations.join(", "))
}

function populate_ticket_order(data) {

  if (is_reserved_seating_mode()) {
    populate_reserved_seat_rows()
    calculate_ticket_totals()
    set_button_state_for_autocompletes()
    return
  }

  if (data === undefined) {
    data = $.parseJSON($("#ticket-items").data('line-items'))
  }
  $("#ticket-display").empty()
  $("#seatlocations").text($("#ticket-line-item-merge").data('seat-assignments'));

  $.each( data, function( key, val ) {
    ticket_class_id = val['id']
    var visible_style
    if (val['web_visible']) {
      visible_style = "front-facing"
    } else {
      visible_style = ""
    }
    var row = document.createElement("div")
    row.setAttribute("class", "grid-x grid-padding-x ticket_line_item line_item " + visible_style)
    row.setAttribute("price", val['ticket_price'])
    row.setAttribute("ticket_type", val['ticket_type'])
    row.setAttribute("data-ticket-class-id", ticket_class_id)
    tli_id = $("#ticket-line-item-merge-" + ticket_class_id).data("ticket-line-item-id")
    if (!(tli_id === undefined)) {
      ctl = document.createElement("input")
      ctl.setAttribute("id","ticket_order_line_items_attributes_" + key + "_id")
      ctl.setAttribute("name", "ticket_order[ticket_line_items_attributes][" + key + "][id]")
      ctl.setAttribute("type","hidden")
      ctl.setAttribute("value",tli_id )
      row.appendChild(ctl)
    }
    ctl = document.createElement("input")
    ctl.setAttribute("id", "ticket_order_ticket_line_items_attributes_" + key + "_ticket_class_id")
    ctl.setAttribute("name", "ticket_order[ticket_line_items_attributes][" + key + "][ticket_class_id]")
    ctl.setAttribute("type","hidden")
    ctl.setAttribute("class","ticket_class_ids")
    ctl.setAttribute("value",ticket_class_id )
    row.appendChild(create_column("6",val['class_name'],ctl))
    qty = document.createElement("span")
    qty_val = $("#ticket-line-item-merge-" + ticket_class_id).data("ticket-count")
    if (qty_val===undefined) {
      qty_val = '0'
    }
    qty.setAttribute("id","ticket_class_qty_display_" + ticket_class_id)
    qty.setAttribute("class","ticket_count right")
    qty.appendChild(document.createTextNode(qty_val))
    ctl = document.createElement('input')
    ctl.setAttribute('id',"ticket_order_ticket_line_items_attributes_" + key + "_ticket_count")
    ctl.setAttribute('class',"ticket_count_control ticket_class_count_" + ticket_class_id)
    ctl.setAttribute("value",qty_val)
    ctl.setAttribute("name", "ticket_order[ticket_line_items_attributes][" + key + "][ticket_count]")
    ctl.setAttribute("type","hidden")
    col = create_column("3","")
    col.appendChild(ctl)
    col.appendChild(qty)
    row.appendChild(col)
    price = document.createElement("span")
    price.setAttribute("class","ticket_price right")
    var priceOverride = $("#ticket-line-item-merge-" + ticket_class_id).data("price-override")
    var hasOverride = priceOverride !== undefined && priceOverride !== null && priceOverride !== ""
    price.appendChild(document.createTextNode(hasOverride ? format_currency(priceOverride) : val['ticket_price']))
    row.appendChild(create_column("3", "", price))

    if (Number(qty_val) === 0) {
      row.style.display = "none"
    }

    $("#ticket-display").append(row)
  });
  calculate_ticket_totals();
  set_button_state_for_autocompletes();
}

function show_ticket_class_row(ticket_class_id) {
  var row = document.querySelector('.ticket_line_item[data-ticket-class-id="' + ticket_class_id + '"]')
  if (row) { row.style.display = "" }
}

function hide_ticket_class_row(ticket_class_id) {
  var row = document.querySelector('.ticket_line_item[data-ticket-class-id="' + ticket_class_id + '"]')
  if (row) { row.style.display = "none" }
}

function update_ticketing_panel(perf_id) {
  // The seatmap is replaced: drop in-flight pending marks. A callback for a
  // different performance ignores the new map (it compares performance ids).
  reset_pending_seats()
  $('#seatmap-area').empty()
  release_temporary_holds_by_uuid(ticket_order_id())

  $.ajax({
    url: seat_assignments_url(performance_id(perf_id)),
    dataType: "html",
    timeout: 2000,
    success: function(html) {
      $("#seatmap-area").html(html)
      get_ticket_classes()
      populate_ticket_order()
      populate_ticket_selector()
      populate_non_seat_picker()
      initialize_seatingmap()
      initialize_seating_assignment()
      console.log("seatmap updated")
    }
  });

  setTimeout(function() {

  }, 600);
}

$(document).ready(function() {
  initialize_seatingmap();
  initialize_seating_assignment();
  initialize_donation_override_edit();
  initialize_remove_reserved_seat();
  initialize_non_seat_picker();
});

function initialize_remove_reserved_seat() {
  $(document).off("click.removeReservedSeat", ".remove-reserved-seat");
  $(document).on("click.removeReservedSeat", ".remove-reserved-seat", function(e) {
    e.preventDefault();
    var saId = $(this).data("seat-assignment-id");
    // Reuse the existing seatingmap-click release path by locating the circle
    // and triggering its click; the handler's "assigned" branch does the POST
    // + row removal + totals update in one place.
    var $circle = $('#seatingmap circle[data-assignment-id="' + saId + '"]');
    if ($circle.length === 0) {
      // Fallback: if circle isn't in DOM (unlikely), POST release directly.
      if (is_seat_pending(saId)) { return; }
      mark_seat_pending(saId)
      $.post(release_url(), { id: saId, order_uuid: ticket_order_id(), cart_token: seat_cart_token() }, function() {
        $(".ticket_line_item[data-seat-assignment-id='" + saId + "']").remove();
        calculate_ticket_totals();
      })
      .fail(seat_request_failed)
      .always(function() { clear_seat_pending(saId) });
      return;
    }
    $circle.trigger('click');
  });
}

function initialize_donation_override_edit() {
  $(document).off("change.donationOverride", ".donation-price-override-edit");
  $(document).on("change.donationOverride", ".donation-price-override-edit", function() {
    var $input = $(this);
    var url = $input.data("update-url");
    var sa_id = $input.data("seat-assignment-id");
    var $status = $input.closest(".grid-x").find(".donation-override-status");
    $status.text("Saving…");
    $.post(url, {
      id: sa_id,
      order_uuid: ticket_order_id(),
      cart_token: seat_cart_token(),
      price_override: $input.val()
    })
    .done(function(response) {
      $status.text("Saved");
      if (typeof calculate_ticket_totals === "function") { calculate_ticket_totals(); }
      setTimeout(function() { $status.text(""); }, 1500);
    })
    .fail(function(xhr) {
      var msg = "Error";
      try { msg = JSON.parse(xhr.responseText).message || msg; } catch (e) {}
      $status.text(msg);
    });
  });
}




