# Be sure to restart your server when you modify this file.

# `https_only: true` in config/server.yml sends the session cookie over HTTPS
# only. A session that is already open carries on: the cookie is written again
# with the attribute at the next request that uses the session.
Rails.application.config.session_store :cookie_store,
                                       key: '_stagemgr_session',
                                       secure: Rails.configuration.x.server_config['https_only'] == true,
                                       same_site: :lax
