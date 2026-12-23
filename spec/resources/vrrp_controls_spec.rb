# frozen_string_literal: true

require 'spec_helper'

describe 'VRRP controls' do
  platform 'ubuntu', '24.04'
  step_into :keepalived_vrrp_instance, :keepalived_vrrp_script, :keepalived_vrrp_sync_group, :keepalived_global_defs
  step_into :keepalived_static_ipaddress, :keepalived_static_routes, :keepalived_virtual_server
  let(:path) { '/etc/keepalived/conf.d/keepalived_vrrp_instance__lan__.conf' }

  context 'with explicit overrides' do
    recipe do
      keepalived_vrrp_instance 'lan' do
        virtual_router_id 5
        authentication 'auth_type' => 'PASS', 'auth_pass' => 'example'
        strict_mode false
        smtp_alert false
      end

      keepalived_vrrp_sync_group 'routers' do
        group %w(lan wan)
        smtp_alert false
      end
    end

    it 'preserves authentication provided through string keys' do
      is_expected.to render_file(path).with_content(/auth_type PASS\s+auth_pass example/)
    end

    it 'overrides global alert and strict policies' do
      is_expected.to render_file(path).with_content('strict_mode false')
      is_expected.to render_file(path).with_content('smtp_alert false')
      is_expected.to render_file('/etc/keepalived/conf.d/keepalived_vrrp_sync_group__routers__.conf').with_content('smtp_alert false')
    end
  end

  context 'with tracking and peer controls' do
    recipe do
      keepalived_vrrp_instance 'lan' do
        virtual_router_id 5
        track_file ['ready weight 2']
        track_process %w(proxy worker)
        track_bfd ['peer1']
        unicast_peer ['192.0.2.1']
        unicast_ttl 2
        check_unicast_src true
        unicast_fault_no_peer true
        notify_master_rx_lower_pri '/opt/reassert'
        notify_priority_changes false
      end
    end

    it 'emits named tracking blocks with ordered entries' do
      is_expected.to render_file(path).with_content(/track_file \{\s+ready weight 2\s+\}/)
      is_expected.to render_file(path).with_content(/track_process \{\s+proxy\s+worker\s+\}/)
      is_expected.to render_file(path).with_content(/track_bfd \{\s+peer1\s+\}/)
    end

    it 'renders explicit unicast controls and notification policy' do
      ['unicast_ttl 2', 'check_unicast_src', 'unicast_fault_no_peer', 'notify_master_rx_lower_pri /opt/reassert', 'notify_priority_changes false'].each do |line|
        is_expected.to render_file(path).with_content(/^  #{Regexp.escape(line)}$/)
      end
    end
  end

  context 'with defaults' do
    recipe do
      keepalived_vrrp_instance 'lan' do
        virtual_router_id 5
      end
    end

    it 'leaves optional controls unset and rejects invalid TTL' do
      is_expected.not_to render_file(path).with_content(/track_|notify_|strict_mode|unicast_|smtp_alert/)
      resource = chef_run.find_resource(:keepalived_vrrp_instance, 'lan')
      expect { resource.unicast_ttl(256) }.to raise_error(Chef::Exceptions::ValidationFailed)
    end
  end

  context 'with script and SNMP options' do
    recipe do
      keepalived_global_defs 'test' do
        script_user 'monitor ops'
        enable_snmp_rfc true
      end

      keepalived_vrrp_script 'probe' do
        script '/opt/check'
        init_fail true
      end
    end

    it 'renders the global options and initial failure state' do
      is_expected.to render_file('/etc/keepalived/conf.d/global_defs.conf').with_content('script_user monitor ops')
      is_expected.to render_file('/etc/keepalived/conf.d/global_defs.conf').with_content(/^  enable_snmp_rfc$/)
      is_expected.to render_file('/etc/keepalived/conf.d/00_keepalived_vrrp_script__probe__.conf').with_content(/^  init_fail$/)
    end
  end

  context 'removing obsolete resources' do
    recipe do
      keepalived_vrrp_instance 'lan' do
        action :delete
      end

      keepalived_static_ipaddress 'obsolete' do
        action :delete
      end
      keepalived_static_routes 'obsolete' do
        action :delete
      end
      keepalived_virtual_server 'obsolete' do
        action :delete
      end
      keepalived_vrrp_sync_group 'obsolete' do
        action :delete
      end
      keepalived_vrrp_script 'probe' do
        action :delete
      end
    end

    it 'deletes fragments without the original creation properties' do
      is_expected.to delete_file(path)
      %w(static_ipaddress static_routes keepalived_virtual_server__obsolete__ keepalived_vrrp_sync_group__obsolete__).each do |basename|
        is_expected.to delete_file("/etc/keepalived/conf.d/#{basename}.conf")
      end
      is_expected.to delete_file('/etc/keepalived/conf.d/00_keepalived_vrrp_script__probe__.conf')
    end
  end
end
