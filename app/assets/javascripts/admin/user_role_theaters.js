// User form (admin/users/_form): the Associated Theaters list applies only to
// a Theater user, so it shows only while that role is chosen. Box office users
// and administrators work across every theater. While hidden, the list is
// disabled, together with the blank hidden field Rails posts ahead of a
// multiple select, so saving posts no theater_ids and leaves the user's existing
// links as they are.
(function() {
  function syncTheaters(roleSelect) {
    var $role = $(roleSelect);
    var isTheaterUser = $role.val() === String($role.data('theater-user-role'));
    var $box = $role.closest('form').find('[data-theater-user-only]');
    $box.toggleClass('hide', !isTheaterUser);
    $box.find('select, input[type=hidden]').prop('disabled', !isTheaterUser);
  }

  $(document).on('change', '[data-theater-user-role]', function() { syncTheaters(this); });
  $(function() { $('[data-theater-user-role]').each(function() { syncTheaters(this); }); });
})();
