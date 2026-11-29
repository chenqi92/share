//! Settings 页（Glacier Liquid Glass 精简版）：
//! 确保 `verify_before_receive` 默认不强开（保持 false），使已信任设备发来的文件可自动无感接收。

use crate::components::{avatar, chip};
use crate::engine_bridge::AppHandle;
use crate::mock;
use adw::prelude::*;
use std::rc::Rc;

fn action_row(title: &str, subtitle: &str) -> adw::ActionRow {
    let mut b = adw::ActionRow::builder().title(title);
    if !subtitle.trim().is_empty() {
        b = b.subtitle(subtitle);
    }
    b.build()
}

pub fn build(handle: Option<&Rc<AppHandle>>) -> gtk::Widget {
    let scroll = gtk::ScrolledWindow::builder()
        .hscrollbar_policy(gtk::PolicyType::Never)
        .vexpand(true)
        .hexpand(true)
        .build();
    let root = gtk::Box::new(gtk::Orientation::Vertical, 18);
    root.set_margin_top(18);
    root.set_margin_bottom(24);
    root.set_margin_start(24);
    root.set_margin_end(24);

    let title = gtk::Label::new(Some(&*t!("settings.title")));
    title.add_css_class("meshdrop-hero");
    title.set_halign(gtk::Align::Start);
    root.append(&title);

    // Self Droplet Summary
    let card = gtk::Box::new(gtk::Orientation::Horizontal, 14);
    card.add_css_class("meshdrop-card");
    card.append(&avatar::avatar(
        &t!("common.me"),
        "#38BDF8",
        44,
        avatar::Ring::Lime,
    ));
    let col = gtk::Box::new(gtk::Orientation::Vertical, 2);
    col.set_hexpand(true);
    col.set_valign(gtk::Align::Center);
    let (name, fp_full, ip_line) = match handle {
        Some(h) => (
            h.engine.display_name.clone(),
            h.fingerprint(),
            t!(
                "settings.device_line",
                ip = h.self_ip.borrow().clone().unwrap_or_else(|| "—".into()),
                port = h.engine.listen_port
            )
            .to_string(),
        ),
        None => {
            let m = mock::me();
            (
                m.name.to_string(),
                m.fingerprint_full.to_string(),
                format!("{} · {}", m.os, m.ip),
            )
        }
    };
    let nm = gtk::Label::new(Some(&name));
    nm.add_css_class("meshdrop-card-title");
    nm.set_halign(gtk::Align::Start);
    col.append(&nm);
    let fp_label = gtk::Label::new(Some(&fp_full));
    fp_label.add_css_class("meshdrop-mono");
    fp_label.add_css_class("meshdrop-muted");
    fp_label.set_halign(gtk::Align::Start);
    fp_label.set_wrap(true);
    fp_label.set_selectable(true);
    col.append(&fp_label);
    let ip = gtk::Label::new(Some(&ip_line));
    ip.add_css_class("meshdrop-meta");
    ip.set_halign(gtk::Align::Start);
    col.append(&ip);
    card.append(&col);
    root.append(&card);

    // ── Visibility &Appearance
    let g_vis = adw::PreferencesGroup::builder()
        .title(t!("settings.visibility_divider").as_ref())
        .build();

    let v1 = action_row(&t!("settings.visible_lan_title"), &t!("settings.visible_lan_sub"));
    let sw1 = gtk::Switch::new();
    sw1.set_valign(gtk::Align::Center);
    if let Some(h) = handle {
        sw1.set_active(h.visible_on_lan());
        let h_c = h.clone();
        sw1.connect_active_notify(move |s| h_c.set_visible_on_lan(s.is_active()));
    } else {
        sw1.set_active(true);
    }
    v1.add_suffix(&sw1);
    v1.set_activatable_widget(Some(&sw1));
    g_vis.add(&v1);

    let t1 = action_row(&t!("settings.color_title"), &t!("settings.color_sub"));
    let drop = gtk::DropDown::from_strings(&[
        t!("settings.color_auto").as_ref(),
        t!("settings.color_light").as_ref(),
        t!("settings.color_dark").as_ref(),
    ]);
    drop.set_valign(gtk::Align::Center);
    let drop_root = root.clone();
    drop.connect_selected_notify(move |d| {
        let mode = match d.selected() {
            1 => crate::theme::ColorMode::Light,
            2 => crate::theme::ColorMode::Dark,
            _ => crate::theme::ColorMode::Auto,
        };
        if let Some(app) = drop_root
            .root()
            .and_then(|r| r.downcast::<gtk::Window>().ok())
            .and_then(|w| w.application())
            .and_then(|a| a.downcast::<adw::Application>().ok())
        {
            crate::theme::set_scheme(&app, mode);
        }
    });
    t1.add_suffix(&drop);
    g_vis.add(&t1);
    root.append(&g_vis);

    // ── VPN & Direct IP Unicast Discovery
    let g_vpn = adw::PreferencesGroup::builder()
        .title(t!("settings.vpn_divider").as_ref())
        .build();

    let vpn_ips_str = match handle {
        Some(h) => {
            let ips = h.vpn_addresses();
            if ips.is_empty() {
                t!("settings.vpn_none").to_string()
            } else {
                ips.join(" · ")
            }
        }
        None => t!("settings.vpn_none").to_string(),
    };
    let vpn_local_row = action_row(&t!("settings.vpn_local_title"), &vpn_ips_str);
    let rescan_btn = gtk::Button::with_label(&t!("settings.vpn_rescan"));
    rescan_btn.add_css_class("meshdrop-pill-btn");
    rescan_btn.set_valign(gtk::Align::Center);
    if let Some(h) = handle {
        let h_scan = h.clone();
        let row_scan = vpn_local_row.clone();
        rescan_btn.connect_clicked(move |_| {
            h_scan.refresh_vpn_discovery();
            let ips = h_scan.vpn_addresses();
            let sub = if ips.is_empty() {
                t!("settings.vpn_none").to_string()
            } else {
                ips.join(" · ")
            };
            row_scan.set_subtitle(&sub);
        });
    } else {
        rescan_btn.set_sensitive(false);
    }
    vpn_local_row.add_suffix(&rescan_btn);
    g_vpn.add(&vpn_local_row);

    let add_peer_row = action_row(&t!("settings.vpn_peers_title"), "");
    let peer_entry = gtk::Entry::builder()
        .placeholder_text(t!("settings.vpn_placeholder").as_ref())
        .valign(gtk::Align::Center)
        .width_chars(20)
        .build();
    let peer_add_btn = gtk::Button::with_label(&t!("settings.vpn_add_btn"));
    peer_add_btn.add_css_class("suggested-action");
    peer_add_btn.set_valign(gtk::Align::Center);
    add_peer_row.add_suffix(&peer_entry);
    add_peer_row.add_suffix(&peer_add_btn);
    g_vpn.add(&add_peer_row);

    let peers_holder = gtk::Box::new(gtk::Orientation::Vertical, 6);
    peers_holder.set_margin_top(6);
    if let Some(h) = handle {
        let h_add = h.clone();
        let entry_c = peer_entry.clone();
        let submit = Rc::new(move || {
            let raw = entry_c.text().trim().to_string();
            if !raw.is_empty() {
                h_add.add_vpn_peer(&raw);
                entry_c.set_text("");
            }
        });
        let s1 = submit.clone();
        peer_add_btn.connect_clicked(move |_| s1());
        let s2 = submit;
        peer_entry.connect_activate(move |_| s2());

        let holder_c = peers_holder.clone();
        let h_obs = h.clone();
        h.observe(h.vpn_peers_rx(), move |peers| {
            while let Some(ch) = holder_c.first_child() {
                holder_c.remove(&ch);
            }
            for p in peers {
                let item = gtk::Box::new(gtk::Orientation::Horizontal, 10);
                item.add_css_class("meshdrop-card-flat");
                let lb = gtk::Label::new(Some(p));
                lb.add_css_class("meshdrop-mono");
                lb.set_halign(gtk::Align::Start);
                lb.set_hexpand(true);
                lb.set_selectable(true);
                item.append(&lb);

                let rm = gtk::Button::with_label(&t!("trust.revoke_btn"));
                rm.add_css_class("destructive-action");
                let h_rm = h_obs.clone();
                let p_owned = p.clone();
                rm.connect_clicked(move |_| {
                    h_rm.remove_vpn_peer(&p_owned);
                });
                item.append(&rm);
                holder_c.append(&item);
            }
        });
    } else {
        peer_entry.set_sensitive(false);
        peer_add_btn.set_sensitive(false);
    }
    root.append(&g_vpn);
    root.append(&peers_holder);

    // ── Trust & Receiving (auto-receive trusted by default; verify_before_receive NOT forced on!)
    let g_sec = adw::PreferencesGroup::builder()
        .title(t!("settings.security_divider").as_ref())
        .build();

    let aa_row = action_row(&t!("settings.auto_accept_title"), &t!("settings.auto_accept_sub"));
    let aa_sw = gtk::Switch::new();
    aa_sw.set_valign(gtk::Align::Center);
    if let Some(h) = handle {
        aa_sw.set_active(h.engine.auto_accept_from_trusted());
        let h_c = h.clone();
        aa_sw.connect_active_notify(move |s| h_c.engine.set_auto_accept(s.is_active()));
    } else {
        aa_sw.set_active(true);
    }
    aa_row.add_suffix(&aa_sw);
    aa_row.set_activatable_widget(Some(&aa_sw));
    g_sec.add(&aa_row);

    let vb_row = action_row(&t!("settings.verify_title"), &t!("settings.verify_sub"));
    let vb_sw = gtk::Switch::new();
    vb_sw.set_valign(gtk::Align::Center);
    if let Some(h) = handle {
        vb_sw.set_active(h.verify_before_receive());
        let h_c = h.clone();
        vb_sw.connect_active_notify(move |s| h_c.set_verify_before_receive(s.is_active()));
    } else {
        vb_sw.set_active(false);
    }
    vb_row.add_suffix(&vb_sw);
    vb_row.set_activatable_widget(Some(&vb_sw));
    g_sec.add(&vb_row);

    let to_row = action_row(&t!("settings.trusted_only_title"), &t!("settings.trusted_only_sub"));
    let to_sw = gtk::Switch::new();
    to_sw.set_valign(gtk::Align::Center);
    if let Some(h) = handle {
        to_sw.set_active(h.trusted_only());
        let h_c = h.clone();
        to_sw.connect_active_notify(move |s| h_c.set_trusted_only(s.is_active()));
    }
    to_row.add_suffix(&to_sw);
    to_row.set_activatable_widget(Some(&to_sw));
    g_sec.add(&to_row);

    let as_row = action_row(
        &t!("settings.auto_accept_stranger_title"),
        &t!("settings.auto_accept_stranger_sub"),
    );
    let as_sw = gtk::Switch::new();
    as_sw.set_valign(gtk::Align::Center);
    if let Some(h) = handle {
        as_sw.set_active(h.auto_accept_stranger());
        let h_c = h.clone();
        as_sw.connect_active_notify(move |s| h_c.set_auto_accept_stranger(s.is_active()));
    }
    as_row.add_suffix(&as_sw);
    as_row.set_activatable_widget(Some(&as_sw));
    g_sec.add(&as_row);

    let e1 = action_row(&t!("settings.tls_title"), &t!("settings.tls_sub"));
    e1.add_suffix(&chip::chip(&t!("settings.tls_chip"), chip::Tone::Lime, false));
    g_sec.add(&e1);

    let e4 = action_row(&t!("settings.reset_title"), &t!("settings.reset_sub"));
    let reset_btn = gtk::Button::with_label(&t!("common.reset"));
    reset_btn.add_css_class("destructive-action");
    reset_btn.set_valign(gtk::Align::Center);
    let window = root.root().and_then(|r| r.downcast::<gtk::Window>().ok());
    reset_btn.connect_clicked(move |_| {
        let dialog = adw::MessageDialog::new(
            window.as_ref(),
            Some(&*t!("settings.reset_dialog_title")),
            Some(&*t!("settings.reset_dialog_body")),
        );
        dialog.add_response("cancel", &t!("common.cancel"));
        dialog.add_response("reset", &t!("settings.reset_confirm"));
        dialog.set_response_appearance("reset", adw::ResponseAppearance::Destructive);
        dialog.set_default_response(Some("cancel"));
        dialog.set_close_response("cancel");
        dialog.connect_response(None, |dlg, resp| {
            if resp == "reset" {
                match meshdrop_core::Identity::reset_storage() {
                    Ok(()) => {
                        let done = adw::MessageDialog::new(
                            None::<&gtk::Window>,
                            Some(&*t!("settings.reset_done_title")),
                            Some(&*t!("settings.reset_done_body")),
                        );
                        done.add_response("ok", &t!("common.ok"));
                        done.set_default_response(Some("ok"));
                        done.present();
                    }
                    Err(e) => {
                        let err = adw::MessageDialog::new(
                            None::<&gtk::Window>,
                            Some(&*t!("settings.reset_fail_title")),
                            Some(&format!("{}", e)),
                        );
                        err.add_response("ok", &t!("common.ok"));
                        err.present();
                    }
                }
            }
            dlg.close();
        });
        dialog.present();
    });
    e4.add_suffix(&reset_btn);
    g_sec.add(&e4);
    root.append(&g_sec);

    // ── Storage & System
    let g_sys = adw::PreferencesGroup::builder()
        .title(t!("settings.behavior_divider").as_ref())
        .build();

    let dl_sub = match handle.and_then(|h| h.save_dir()) {
        Some(dir) => t!(
            "settings.download_custom_sub",
            dir = dir.display().to_string()
        )
        .to_string(),
        None => t!("settings.download_sub").to_string(),
    };
    let b3 = action_row(&t!("settings.download_title"), &dl_sub);
    let choose = gtk::Button::with_label(&t!("common.choose"));
    choose.add_css_class("meshdrop-pill-btn");
    choose.set_valign(gtk::Align::Center);
    if let Some(h) = handle {
        let h_c = h.clone();
        let row_c = b3.clone();
        choose.connect_clicked(move |btn| {
            let window = btn.root().and_then(|r| r.downcast::<gtk::Window>().ok());
            let dialog = gtk::FileDialog::builder()
                .title(&*t!("settings.download_choose_title"))
                .modal(true)
                .build();
            let h_inner = h_c.clone();
            let row_inner = row_c.clone();
            dialog.select_folder(
                window.as_ref(),
                gtk::gio::Cancellable::NONE,
                move |res| {
                    if let Ok(folder) = res {
                        if let Some(path) = folder.path() {
                            h_inner.set_save_dir(Some(path.clone()));
                            row_inner.set_subtitle(&t!(
                                "settings.download_custom_sub",
                                dir = path.display().to_string()
                            ));
                        }
                    }
                },
            );
        });
    } else {
        choose.set_sensitive(false);
    }
    b3.add_suffix(&choose);
    if let Some(h) = handle {
        let reset = gtk::Button::with_label(&t!("settings.download_reset"));
        reset.add_css_class("meshdrop-pill-btn");
        reset.set_valign(gtk::Align::Center);
        let h_c = h.clone();
        let row_c = b3.clone();
        reset.connect_clicked(move |_| {
            h_c.set_save_dir(None);
            row_c.set_subtitle(&t!("settings.download_sub"));
        });
        b3.add_suffix(&reset);
    }
    g_sys.add(&b3);

    let clip_row = action_row(
        &t!("settings.clipboard_sync_title"),
        &t!("settings.clipboard_sync_sub"),
    );
    let clip_sw = gtk::Switch::new();
    clip_sw.set_valign(gtk::Align::Center);
    if let Some(h) = handle {
        clip_sw.set_active(h.clipboard_sync());
        let h_c = h.clone();
        clip_sw.connect_active_notify(move |s| h_c.set_clipboard_sync(s.is_active()));
    }
    clip_row.add_suffix(&clip_sw);
    clip_row.set_activatable_widget(Some(&clip_sw));
    g_sys.add(&clip_row);

    let login_row = action_row(
        &t!("settings.launch_login_title"),
        &t!("settings.launch_login_sub"),
    );
    let login_sw = gtk::Switch::new();
    login_sw.set_valign(gtk::Align::Center);
    login_sw.set_active(meshdrop_core::autostart::is_enabled());
    login_sw.connect_active_notify(|s| {
        if let Err(e) = meshdrop_core::autostart::set_enabled(s.is_active()) {
            log::warn!("autostart 设置失败: {}", e);
        }
    });
    login_row.add_suffix(&login_sw);
    login_row.set_activatable_widget(Some(&login_sw));
    g_sys.add(&login_row);
    root.append(&g_sys);

    // ── Web Gateway
    let gw_group = adw::PreferencesGroup::builder()
        .title(t!("settings.gateway_divider").as_ref())
        .build();

    let (gw_status_text, gw_status_sub) = match handle {
        Some(h) => match h.gateway_port() {
            Some(p) => (
                t!("settings.gateway_running", port = p).to_string(),
                t!("settings.gateway_running_sub", port = p).to_string(),
            ),
            None => (
                t!("settings.gateway_stopped").to_string(),
                t!("settings.gateway_stopped_sub").to_string(),
            ),
        },
        None => (
            t!("settings.gateway_mock").to_string(),
            t!("settings.gateway_mock_sub").to_string(),
        ),
    };

    let gw_row = action_row(&gw_status_text, &gw_status_sub);
    let online = match handle.and_then(|h| h.gateway_port()) {
        Some(_) => chip::chip(&t!("settings.gateway_live"), chip::Tone::Lime, false),
        None => chip::chip(&t!("settings.gateway_off"), chip::Tone::Outline, false),
    };
    gw_row.add_suffix(&online);
    gw_group.add(&gw_row);

    let code_str = handle
        .and_then(|h| h.pairing_code())
        .unwrap_or_else(|| "—".into());
    let code_row = action_row(&t!("settings.code_title"), &t!("settings.code_sub"));
    let code_label = gtk::Label::new(Some(&code_str));
    code_label.add_css_class("meshdrop-mono");
    code_label.set_markup(&format!(
        "<span font_family=\"Geist Mono\" font_weight=\"700\" size=\"17000\" letter_spacing=\"600\">{}</span>",
        glib::markup_escape_text(&code_str)
    ));
    code_label.set_valign(gtk::Align::Center);
    code_label.set_selectable(true);
    code_row.add_suffix(&code_label);
    gw_group.add(&code_row);

    root.append(&gw_group);

    scroll.set_child(Some(&root));
    scroll.upcast()
}
