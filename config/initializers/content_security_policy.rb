# Be sure to restart your server when you modify this file.

# What the pages are expected to load. Report-only: browsers block nothing and
# report anything else to PolicyReportsController, and NoticeDigest emails the
# reports. Inline scripts and styles are allowed because many templates use
# them; reporting each would bury the useful reports.
Rails.application.config.content_security_policy do |policy|
  policy.default_src     :self
  policy.script_src      :self, :unsafe_inline
  policy.style_src       :self, :unsafe_inline
  policy.img_src         :self, :data, :https
  policy.font_src        :self, :data
  policy.object_src      :none
  policy.frame_ancestors :self
  policy.base_uri        :self
  policy.form_action     :self

  # Read at each response: the mount point is known only after the initializers.
  policy.report_uri(-> { "#{Rails.application.config.relative_url_root}/policy_reports" })
end

Rails.application.config.content_security_policy_report_only = true
