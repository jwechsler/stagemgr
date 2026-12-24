//= require_this
//= require admin/markdown_editor
//= require admin/email_preview
//= require admin/user_role_theaters
// setup dataTable with standard active switch selector. Call from ready state
function setupActiveSwitchOnDataTable(table_selector, status_column_idx) {
  $("div.toolbar-buttons").html('<a style="margin-right:6px; width:10em;" id="active-switch" href="#" class="tiny button right" >Active</a>');
    var settings = $(table_selector).dataTable().fnSettings();
    var activeSwitch = $('#active-switch');
    var table = $(table_selector).DataTable();

    if ((typeof settings.aoPreSearchCols[status_column_idx] == 'undefined') ||settings.aoPreSearchCols[status_column_idx].sSearch.length==0) {
      activeSwitch.text('Show Active')
    } else {
      activeSwitch.text('Show All')
    }
    activeSwitch.prop('checked',true);
    activeSwitch.on('click', function () {
      cSearch = settings.aoPreSearchCols[status_column_idx].sSearch
      if (cSearch.length==0) {
        find_text = "^Active$";
        $(this).text('Show All')
      } else {
        find_text = ""
        $(this).text('Show Active')
      }
      table.column(status_column_idx)
        .search( find_text , true, false )
        .draw();

    });
}


//
setInterval("refresh_window();",28805000);

function refresh_window(){
  window.location = location.href;
};


// Called from inline onclick handlers, which ignore the return value; the
// form is submitted once the user confirms in the reveal dialog.
function confirmSubmit(prompt, val) {
  revealConfirm(prompt).then(function(confirmed) {
    if (!confirmed) { return; }
    $('.submit-button').prop('disabled', true);
    $('#submit_action').val(val);
    $('.simple_form').submit();
    // @todo disable button with processing instructions
  });
};

function submitForm(val) {
  $('#submit_action').val(val);
  $('#admin_ticket_order_form').submit();
};

// Email Attendees Modal Handlers
$(document).ready(function() {
  console.log('Admin application JS loaded');

  // Get the app root path from meta tag
  var appRootPath = $('meta[name="app-root-path"]').attr('content') || '';

  // Foundation will auto-initialize elements with data-reveal attribute
  // No need to manually initialize

  // Fix Foundation disabling buttons - force enable Cancel and Close buttons when modal opens
  $(document).on('open.zf.reveal', '#email-attendees-modal', function() {
    $('#email-attendees-modal button.secondary').prop('disabled', false);
    $('#email-attendees-modal .close-button').prop('disabled', false);
  });

  // Open modal and fetch recipient count
  $(document).on('click', '.email-attendees-btn', function(e) {
    e.preventDefault();
    console.log('Email attendees button clicked');

    var performanceId = $(this).data('performance-id');
    var performanceCode = $(this).data('performance-code');
    var theaterId = $(this).data('theater-id');
    var productionId = $(this).data('production-id');
    var productionName = $(this).data('production-name');
    var performanceDate = $(this).data('performance-date');

    console.log('Performance ID:', performanceId, 'Theater ID:', theaterId, 'Production ID:', productionId);

    // Store IDs in hidden fields
    $('#broadcast-performance-id').val(performanceId);
    $('#broadcast-theater-id').val(theaterId);
    $('#broadcast-production-id').val(productionId);

    // Pre-fill subject with production name and date
    $('#broadcast-subject').val('Important update regarding ' + productionName + ' on ' + performanceDate);

    // Reset form
    $('#broadcast-body').val('');
    document.getElementById('broadcast-body').dispatchEvent(new Event('input')); // refresh the markdown preview
    $('#broadcast-from-address').val('');

    // Disable send button while loading
    $('#confirm-broadcast').prop('disabled', true);
    $('#recipient-count').text('Loading...').removeClass('success alert').addClass('secondary');

    // Fetch recipient count
    var url = appRootPath + '/admin/theaters/' + theaterId + '/productions/' + productionId + '/performances/' + performanceId + '/email_attendees_form';
    console.log('Fetching recipient count from:', url);

    $.ajax({
      url: url,
      method: 'GET',
      success: function(data) {
        console.log('Recipient count response:', data);
        var count = data.recipient_count;
        $('#recipient-count').text(count).removeClass('secondary');
        $('#send-button-count').text(count);

        if (count > 0) {
          $('#recipient-count').addClass('success');
          $('#confirm-broadcast').prop('disabled', false);
        } else {
          $('#recipient-count').addClass('alert');
          $('#confirm-broadcast').prop('disabled', true);
        }
      },
      error: function(xhr, status, error) {
        console.error('Error loading recipient count:', status, error, xhr.responseText);
        $('#recipient-count').text('Error loading').removeClass('secondary').addClass('alert');
        $('#confirm-broadcast').prop('disabled', true);
        revealAlert('Error loading recipient count. Please try again.');
      }
    });

    // Open modal
    $('#email-attendees-modal').foundation('open');
  });

  // Send broadcast
  $(document).on('click', '#confirm-broadcast', function(e) {
    e.preventDefault();

    // Validate form first
    var subject = $('#broadcast-subject').val().trim();
    var fromAddress = $('#broadcast-from-address').val();
    var body = $('#broadcast-body').val().trim();

    if (!subject || !fromAddress || !body) {
      revealAlert('Please fill in all required fields.');
      return;
    }

    var recipientCount = $('#recipient-count').text();
    var $sendButton = $(this);

    revealConfirm('Are you sure you want to send this email to ' + recipientCount + ' recipients?', {
      confirmText: 'Send Email'
    }).then(function(confirmed) {
      if (confirmed) {
        sendBroadcast($sendButton, subject, fromAddress, body, recipientCount);
      }
    });
  });

  function sendBroadcast($sendButton, subject, fromAddress, body, recipientCount) {
    // Disable button to prevent double-submission
    $sendButton.prop('disabled', true).text('Sending...');

    var performanceId = $('#broadcast-performance-id').val();
    var theaterId = $('#broadcast-theater-id').val();
    var productionId = $('#broadcast-production-id').val();

    var appRootPath = $('meta[name="app-root-path"]').attr('content') || '';
    var url = appRootPath + '/admin/theaters/' + theaterId + '/productions/' + productionId + '/performances/' + performanceId + '/send_broadcast';

    $.ajax({
      url: url,
      method: 'POST',
      data: {
        subject: subject,
        from_address: fromAddress,
        body: body
      },
      success: function(data) {
        // The notice opens over the modal; the modal closes and the button
        // resets only once the user dismisses it, as with the old native alert.
        if (data.success) {
          revealAlert(data.message).then(function() {
            $('#email-attendees-modal').foundation('close');
            // Reset form
            $('#email-attendees-form')[0].reset();
            document.getElementById('broadcast-body').dispatchEvent(new Event('input'));
            resetSendButton();
          });
        } else {
          revealAlert('Error: ' + data.message).then(resetSendButton);
        }
      },
      error: function(xhr) {
        var message = 'Error sending broadcast. Please try again.';
        if (xhr.responseJSON && xhr.responseJSON.message) {
          message = 'Error: ' + xhr.responseJSON.message;
        }
        revealAlert(message).then(resetSendButton);
      }
    });

    function resetSendButton() {
      $('#confirm-broadcast').prop('disabled', false).text('Send Email to ' + recipientCount + ' Recipients');
    }
  }
});

// Allocation sync status polling — auto-clears banner when background job finishes
$(document).ready(function() {
  var $banner = $('#allocation-status-banner');
  if ($banner.length === 0) return;

  var statusUrl = $banner.data('status-url');
  if (!statusUrl || $banner.hasClass('hide')) return;

  var pollInterval = setInterval(function() {
    $.ajax({
      url: statusUrl,
      method: 'GET',
      dataType: 'json',
      success: function(data) {
        if (!data.syncing) {
          $banner.addClass('hide');
          clearInterval(pollInterval);
        }
      }
    });
  }, 5000);
});

// The allocation grid's compact "propagate availability" toggle
// (admin/performances/_form, non-auto-attach classes). Flips the hidden
// propagate_available flag submitted with the performance form; nothing
// happens until the performance is saved. It is offered whether or not the
// row's Available box is checked: the row is fanned out as-is, on or off.
$(document).on('click', '#ticket-class-listing .propagate-availability-toggle', function() {
  var $btn = $(this);
  var $flag = $btn.siblings('.propagate-availability-flag');
  var activating = $flag.val() !== '1';
  $flag.val(activating ? '1' : '0');
  $btn.toggleClass('is-active', activating).attr('aria-pressed', String(activating));
});

// Resourced ticket class sync polling — the show page's warning sections are
// suppressed server-side while the sync job runs, so reload (rather than just
// hide the banner) to reveal any real class_code-conflict warnings.
$(document).ready(function() {
  var $banner = $('#resource-sync-status-banner');
  if ($banner.length === 0) return;

  var statusUrl = $banner.data('status-url');
  if (!statusUrl) return;

  var pollInterval = setInterval(function() {
    $.ajax({
      url: statusUrl,
      method: 'GET',
      dataType: 'json',
      success: function(data) {
        if (!data.syncing) {
          clearInterval(pollInterval);
          window.location.reload();
        }
      }
    });
  }, 5000);
});
