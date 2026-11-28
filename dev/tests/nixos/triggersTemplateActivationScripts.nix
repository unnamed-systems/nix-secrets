{
  pkgs,
  nixosModule,
  shared,
  ...
}:
pkgs.testers.runNixOSTest {
  name = "triggersTemplateActivationScripts";

  nodes.machine = { config, ... }: {
    imports = [
      nixosModule
      shared.minimalNoActivate
    ];

    system.switch.enable = true;

    security.nix-secrets = {
      ciMode.usePlaceholders = true;
      activate.method = "activationScripts";

      secrets.password = {
        placeholder = "secret-value";
      };

      templates.text = {
        content = "rendered ${config.security.nix-secrets.secrets.password.templateKey}";
        isSymlink = false;
        reloadUnits = [ "trigger-reload.service" ];
        restartUnits = [ "trigger-restart.service" ];
      };
    };

    systemd.services.trigger-reload = {
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.coreutils}/bin/touch /tmp/reload-triggered";
        ExecReload = "${pkgs.coreutils}/bin/touch /tmp/reload-triggered";
      };
    };

    systemd.services.trigger-restart = {
      startLimitIntervalSec = 0;
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.coreutils}/bin/touch /tmp/restart-triggered";
      };
    };
  };

  testScript = { nodes, ... }: ''
    import shlex

    activate = ${builtins.toJSON (nodes.machine.security.nix-secrets.activate.command false)}
    switch_to_configuration = "/run/current-system/bin/switch-to-configuration test"

    template_path = ${builtins.toJSON nodes.machine.security.nix-secrets.templates.text.path}

    def clear_triggers():
      machine.succeed("rm -f /tmp/reload-triggered /tmp/restart-triggered")

    def wait_for_trigger_jobs():
      machine.wait_for_unit("trigger-reload.service")
      machine.wait_for_unit("trigger-restart.service")

    def assert_triggers(expected, label):
      machine.succeed(switch_to_configuration)
      wait_for_trigger_jobs()
      reload_triggered = machine.succeed("test -f /tmp/reload-triggered && echo yes || echo no").strip() == "yes"
      restart_triggered = machine.succeed("test -f /tmp/restart-triggered && echo yes || echo no").strip() == "yes"
      assert reload_triggered == expected, f"{label}: unexpected reload trigger"
      assert restart_triggered == expected, f"{label}: unexpected restart trigger"

    clear_triggers()
    machine.succeed(activate)
    machine.succeed(f"test -f {shlex.quote(template_path)}")
    rendered = machine.succeed(f"cat {shlex.quote(template_path)}")
    assert rendered == "rendered secret-value", f"unexpected rendered template: {rendered!r}"
    assert_triggers(True, "missing path")

    clear_triggers()
    machine.succeed(activate)
    assert_triggers(False, "unchanged template")

    clear_triggers()
    machine.succeed(f"printf wrong > {shlex.quote(template_path)}")
    machine.succeed(activate)
    assert_triggers(True, "changed content")

    clear_triggers()
    machine.succeed(f"chmod 0666 {shlex.quote(template_path)}")
    machine.succeed(activate)
    assert_triggers(True, "changed permissions")

    clear_triggers()
    machine.succeed(f"chown 1000:1000 {shlex.quote(template_path)}")
    machine.succeed(activate)
    assert_triggers(True, "changed ownership")

    clear_triggers()
    machine.succeed(f"cp {shlex.quote(template_path)} /tmp/template-content")
    machine.succeed(f"rm -f {shlex.quote(template_path)}")
    machine.succeed(f"ln -s /tmp/template-content {shlex.quote(template_path)}")
    machine.succeed(activate)
    assert_triggers(True, "changed isSymlink")
    machine.succeed(f"test -f {shlex.quote(template_path)}")
    machine.succeed(f"! test -L {shlex.quote(template_path)}")
  '';
}
