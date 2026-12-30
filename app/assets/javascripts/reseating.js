//= require seat_map


function commit_reseating_url() {
  return $('#seating-config').data('commit-reseating-url')
}

// Zoned pricing: zones served by the ticket classes already on this order.
// A replacement seat must sit in one of these zones ("*" serves any zone).
function order_class_zones() {
  var raw = $('#seating-config').attr('data-order-class-zones') || '';
  return raw.length ? raw.split(',') : [];
}

function zone_allowed_for_order(seatZone) {
  var zones = order_class_zones();
  if (zones.length === 0) { return true; }
  for (var i = 0; i < zones.length; i++) {
    if (zones[i] === '*' || zones[i] === seatZone) { return true; }
  }
  return false;
}

// Visually dim available seats the order's ticket classes cannot move into.
function mark_zone_blocked_seats() {
  $('#seatingmap circle[data-status="available"]').each(function() {
    var blocked = !zone_allowed_for_order(String($(this).data('zone') || ''));
    $(this).toggleClass('zone-blocked', blocked);
  });
}

function rollback_reseating_url() {
  return $('#seating-config').data('rollback-reseating-url')
}

$(document).ready(function() {
  // True once this opening of Change Seating has been finalized. Closing the
  // modal rolls back an unfinished change; a finalized one has nothing to undo.
  var isSeatingFinalized = false;

  // The order page does not reload when a change ends, so the map and seat
  // lists are brought back in step with the server at finalize and rollback.
  // settledSeating is the map as the server last settled it.
  var settledSeating = captureSettledSeating();

  function captureSettledSeating() {
    var statuses = {};
    $('#seatingmap circle').each(function() {
      var status = String($(this).data('status'));
      // A rollback turns a releasing seat (an abandoned earlier change) back into assigned.
      statuses[$(this).data('assignment-id')] = (status == 'releasing') ? 'assigned' : status;
    });
    return { statuses: statuses, seatList: $('#original-seat-list').text() };
  }

  function showSeatList(seatList) {
    $('#original-seat-list').text(seatList)
    $('#updated-seat-list').text(seatList)
    $('#finalize-seating').addClass('disabled')
  }

  // Seats other orders took during this change stay unavailable.
  function restoreSettledSeating() {
    $('#seatingmap circle').each(function() {
      if (String($(this).data('status')) == 'unavailable') { return; }
      var settled = settledSeating.statuses[$(this).data('assignment-id')];
      if (settled) { update_seating_attributes(this, settled) }
    });
    showSeatList(settledSeating.seatList)
  }

  function settleFinalizedSeating(seatList) {
    $('#seatingmap circle').each(function() {
      if (String($(this).data('status')) == 'releasing') {
        update_seating_attributes(this, 'available')
      }
    });
    showSeatList(seatList)
    settledSeating = captureSettledSeating();
  }

  $("#seating-control").click(function() {
    // The order page does not reload after a finalize, so each opening starts a new change.
    isSeatingFinalized = false;
    $('#change-seats').foundation('open');

    setTimeout(function() {
      initialize_seatingmap()
      mark_zone_blocked_seats()
    },1000)

  });

  // reseating click handler
  $('#seatingmap circle').click( function(e) {
    e.preventDefault();
    var data = $('#seatingmap').data('maphilight') || {};
    data.alwaysOn = true;
    e_reference = '[data-assignment-id=' + $(this).data('assignment-id') + ']'

    starting_status = String($(this).data('status'));
    assignment_id = $(this).data('assignment-id')
    data_key = $(this).data('key')
    max_tix = $("#number-of-tickets").text()
    // A request for this seat is still in flight: ignore the repeat click.
    if (is_seat_pending(assignment_id)) { return; }
    var clicked_id = assignment_id
    switch (starting_status) {
      case "available":
      case "releasing":
        // Zoned pricing: refuse cross-zone targets client-side; the server
        // enforces the same rule in reserve and commit_reseating.
        var seatZone = String($(this).data('zone') || '');
        if (!zone_allowed_for_order(seatZone)) {
          revealAlert("Seat " + $(this).data('location') + " (zone " + seatZone + ") is not available for your ticket type");
          break;
        }
        mark_seat_pending(clicked_id)
        $.post( reserve_url(),
              { 'id': clicked_id,
                 'order_uuid': ticket_order_id(),
                 'cart_token': seat_cart_token(),
                 'max_tickets': max_tix
              }, function( response, status ) {
                e_reference = '[data-assignment-id='+response['id']+']'
                data_key = response['id']+','+response['status']
                $.each(response['unavailable'], function(index,value) {
                  unavail_key = value + ',unavailable'
                  $('[data-assignment-id='+value+']').attr('data-key',unavail_key)
                  $('[data-assignment-id='+value+']').attr('data-status','unavailable')
                  $('[data-assignment-id='+value+']').data('key',unavail_key)
                  $('[data-assignment-id='+value+']').data('status','unavailable')
                  // $( '[data-assignment-id='+value+']').mapster('deselect')
                });
                if (response['status'] == 'unavailable') {
                  revealAlert("Sorry, that seat is no longer available")
                } else if (response['status'] == 'assigned') {
                  update_seating_attributes(e_reference, response['status'])
                } else {
                  revealAlert("You can only assign " + max_tix + ((max_tix==1) ? " seat" : " seats"))
                  // $( e_reference ).mapster('deselect')
                }
                // $('img.seatingmap').mapster('rebind',mapster_options())
                $("#updated-seat-list").text(response['current_seat_assignments'])
                num_tix = parseInt(response['ticket_count'])

                if (num_tix == parseInt($("#number-of-tickets").text())) {
                  $("#finalize-seating").removeClass("disabled")
                } else {
                  $("#finalize-seating").addClass("disabled")
                }
              })
              .fail(seat_request_failed)
              .always(function() { clear_seat_pending(clicked_id) });

        break;
      case "assigned":
        mark_seat_pending(clicked_id)
        $.post( release_url(),
          { 'id': clicked_id,
             'order_uuid': ticket_order_id(),
             'cart_token': seat_cart_token(),
             'reseating': true,
          }, function( response, status ) {
            e_reference = '[data-assignment-id='+response['id']+']'

            if ((response['status'] == 'available') || (response['status'] == 'releasing'))  {
              update_seating_attributes(e_reference, response['status'])
              ticket_class_id = response['ticket_class_id']
              //data_key = (response['status']=='unavailable')? 'unavailable' : response['id']+','+response['status'];
              data_key = response['id'] + ',' + response['status']
              console.log('status = ' + response['status'])
              console.log(response)
              $("#updated-seat-list").text(response['current_seat_assignments'])
              num_tix = parseInt(response['ticket_count'])
              if (num_tix == parseInt($("#number-of-tickets").text())) {
                $("#finalize-seating").removeClass("disabled")
              } else {
                $("#finalize-seating").addClass("disabled")
              }

            }
          })
          .fail(seat_request_failed)
          .always(function() { clear_seat_pending(clicked_id) });
          break;
        
    };

  });


  $("#finalize-seating").click(function() {
    if (!$(this).hasClass("disabled")) {
      $.post(commit_reseating_url(),
        { 'order_uuid': ticket_order_id(),
          'cart_token': seat_cart_token()
      }, function(response, status) {
        console.log('response is ' + response['status'])
        if (response['status'] == 'success') {
          settleFinalizedSeating(response['current_seat_assignments'])
          isSeatingFinalized = true;
          $('#change-seats').foundation('close')
          console.log("success")
          setTimeout(function () {
            $("#seatinglist").text(response['current_seat_assignments'])
          }, 800)

        } else {
          console.log("failure")
          revealAlert(response['message'] || 'Unable to finalize seating')
        }
      });
    }
  });

  // Only the reseating modal: Foundation marks every reveal [data-reveal],
  // including the shared confirm dialog, and none of them should roll back.
  // A finalized change is not rolled back either.
  $(document).on('closed.zf.reveal', '#change-seats', function (e) {
    if (e.target !== this) { return; }
    if (isSeatingFinalized) { return; }
    $.post(rollback_reseating_url(),
      { 'order_uuid': ticket_order_id(),
        'cart_token': seat_cart_token()
      }, function(response, status) {
        restoreSettledSeating()
      })
      // On failure the server still holds the pending change the map shows.
      .fail(seat_request_failed);
  });

});


