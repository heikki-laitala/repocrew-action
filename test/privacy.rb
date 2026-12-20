# Run from the Action root with ruby test/privacy.rb.
require 'yaml'
require 'open3'
require 'minitest/autorun'

class WorkflowPrivacy < Minitest::Test
  def load_yaml(path)
    YAML.respond_to?(:unsafe_load_file) ? YAML.unsafe_load_file(path) : YAML.load_file(path)
  end

  def setup
    @workflow = load_yaml('.github/workflows/run.yml')
    @jobs = @workflow.fetch('jobs')
  end

  def test_no_global_run_details
    assert_empty @workflow.fetch('env', {})
    refute_match(/inputs\.(goal|max_spend_usd)\b/, File.read('.github/workflows/run.yml'))
    refute_includes File.read('action.yml'), 'GITHUB_ENV'
  end

  def test_missing_openai_key_stops_before_checkout
    step = @jobs.fetch('initialize').fetch('steps').first
    assert_equal "inputs.mode == 'codex'", step['if']
    assert_equal '.', step['working-directory']
    assert_equal({ 'HAS_OPENAI_KEY' => "${{ secrets.OPENAI_API_KEY != '' }}" }, step['env'])
    output, status = Open3.capture2e({ 'HAS_OPENAI_KEY' => 'false' }, 'bash', '-e', '-c', step.fetch('run'))
    refute status.success?
    assert_includes output, '::error::Missing OPENAI_API_KEY'
    _, status = Open3.capture2e({ 'HAS_OPENAI_KEY' => 'true' }, 'bash', '-e', '-c', step.fetch('run'))
    assert status.success?
  end

  def test_follow_up_only_after_live_factory_pr_delivery
    follow = @jobs.fetch('follow')
    assert_equal %w[initialize report tasks], follow['needs']
    ["needs.tasks.result == 'success'", 'inputs.follow_up', "inputs.mode == 'codex'",
     "inputs.strategy == 'factory'", "inputs.delivery == 'pull-requests'",
     "inputs.delivery == 'auto-merge'", '!cancelled()'].each do |gate|
      assert_includes follow['if'], gate
    end
    assert_equal '${{ inputs.follow_up }}', @jobs.dig('tasks','with','follow_up')
    nested = load_yaml('.github/workflows/task.yml')
    assert_equal '${{ inputs.follow_up }}', nested.dig('jobs','deliver','steps',-1,'env','FOLLOW_UP')
    env = follow['steps'].last.fetch('env')
    assert_equal '${{ needs.report.outputs.snapshot }}', env['SNAPSHOT']
    assert_equal '${{ secrets.REPOCREW_TOKEN }}', env['GH_TOKEN']
    assert_equal '${{ steps.checks.outputs.image }}', env['WORKER_IMAGE']
  end

  def test_scope_and_automation
    steps = @jobs.values.flat_map { |job| job.fetch('steps', []) }
    assert_equal ['repocrew start','repocrew work','repocrew follow'], steps.select{|s| s.fetch('env', {}).values.include?('${{ secrets.OPENAI_API_KEY }}')}.map{|s| s['run']}
    steps.each do |s|
      next unless s.to_s.include?('OPENAI_API_KEY')
      assert_includes s['if'].to_s, "inputs.mode == 'codex'"
    end
    verify = steps.find{|s| s['run'].to_s.include?('$VERIFY')}
    refute_match(/TOKEN|KEY|GOAL|repocrew filter/,verify.to_s)
    assert @jobs.values.none?{|j|j.key?('environment')}
  end

  def test_preflight
    init = @jobs['initialize']['steps']
    build = init.find { |s| s['id']=='checks' }
    assert build
    assert_equal build, @jobs['workers']['steps'].find { |s| s['id']=='checks' }
    gate = init.find { |s| s['run']=='repocrew preflight' }
    assert gate
    assert_operator init.index(build), :<, init.index(gate)
    assert_operator init.index(gate), :<, init.index { |s| s['run']=='repocrew start' }
    assert_includes gate['env'].fetch('WORKER_CHECK'), 'inputs.worker_check'
    assert_includes gate['env'].fetch('WORKER_IMAGE'), 'steps.checks.outputs.image'
    refute_match(/secrets|TOKEN|KEY/,gate.to_s)
    %w[workers report].each { |j| assert_includes @jobs[j]['if'], "inputs.mode != 'preflight'" }
    debug = init.find { |s| s['run']=='repocrew diagnose' }
    assert_includes debug['if'], "inputs.mode == 'preflight'"
    assert_includes debug['if'], 'inputs.debug'
    refute_match(/OPENAI|CODEX|GH_TOKEN/,debug.to_s)
  end

  def test_worker_validation
    steps = @jobs['workers']['steps']
    build = steps.find { |s| s['id'] == 'checks' }
    assert build
    assert_includes build['run'], 'git archive HEAD'
    refute_match(/TOKEN|KEY/, build.to_s)
    assert_includes build['if'], "inputs.strategy == 'factory'"
    assert_includes steps.last['env'].fetch('WORKER_IMAGE'), 'steps.checks.outputs.image'
    assert_includes steps.last['env'].fetch('WORKER_CHECK'), 'inputs.worker_check'
  end

  def test_delivery_pins_review_state
    assert_includes @jobs['report']['outputs'].fetch('snapshot'), 'steps.report.outputs.snapshot'
    assert_equal '${{ needs.report.outputs.snapshot }}', @jobs['deliver']['steps'].last['env'].fetch('SNAPSHOT')
  end

  def test_manual_example
    job = load_yaml('examples/repocrew.yml')['jobs']['factory']
    assert_equal true, job['with']['dispatch_inputs']
    refute job['with'].key?('goal')
    refute job['with'].key?('max_spend_usd')
    assert job['secrets'].key?('REPOCREW_STATE_KEY')
  end

  def test_smoke_checks_private_history
    smoke = File.read('.github/workflows/smoke.yml')
    refute_includes smoke, 'marks task'
    assert_includes smoke, 'ruby test/privacy.rb'
    assert_includes smoke, 'canary=$(openssl rand -hex 24)'
    assert_includes smoke, 'git diff-tree'
    assert_includes smoke, 'Estimated API spend'
    assert_includes smoke, 'team messages'
    assert_includes smoke, 'send_message'
  end

  def test_demo_has_no_credential_environment
    @jobs.values.each do |job|
      job.fetch('steps', []).each do |step|
        if step['run']=='repocrew diagnose'
          assert_includes step['if'], "inputs.mode == 'preflight'"
          assert_equal ['REPOCREW_STATE_KEY'],step['env'].keys.grep(/TOKEN|KEY|GOAL|BUDGET/)
          next
        end
        next if [job['if'],step['if']].join.include?("inputs.mode == 'codex'")
        refute_match(/TOKEN|KEY|GOAL|BUDGET/, step.fetch('env',{}).keys.reject{|k| k=='HAS_TOKEN'}.join)
      end
    end
  end
  def test_private_goals_never_enter_dispatch_metadata
    public_job = load_yaml('examples/repocrew.yml')
    fields = (public_job['on'] || public_job[true])['workflow_dispatch']['inputs']
    %w[goal max_spend_usd].each { |k| assert_includes fields[k]['description'], 'visible' }
    private_job = load_yaml('examples/private-goal.yml')
    trigger = (private_job['on'] || private_job[true])['workflow_dispatch']
    assert_empty (trigger || {}).fetch('inputs', {}).keys & %w[goal max_spend_usd]
    job = private_job['jobs']['factory']
    refute job['with'].fetch('dispatch_inputs', false)
    %w[REPOCREW_GOAL REPOCREW_BUDGET REPOCREW_STATE_KEY OPENAI_API_KEY].each do |k|
      assert_equal '${{ secrets.' + k + ' }}', job['secrets'][k]
    end
  end
end

class WorkflowPrivacy
  def test_auto_check
    inputs = (@workflow['on'] || @workflow[true])['workflow_call']['inputs']
    assert_equal true, inputs.fetch('auto_detect')['default']
    %w[initialize workers].each do |name|
      steps = @jobs[name]['steps']
      build = steps.find { |s| s['id']=='checks' }
      assert_includes build.fetch('run'), 'repocrew detect'
      assert_includes build.fetch('run'), '[[ -z "$DOCKERFILE" && -z "$CHECK" ]]'
      assert_includes build['if'], 'inputs.auto_detect'
      assert steps.any? { |s| s.dig('env','WORKER_CHECK').to_s.include?('steps.checks.outputs.check') }
      next if name=='initialize'
      assert steps[0...steps.index(build)].any? { |s| s.dig('env','BASE').to_s.include?('needs.initialize.outputs.base') }
    end
  end
end

class WorkflowPrivacy
  def test_independent_tasks
    jobs = load_yaml('.github/workflows/run.yml')['jobs']
    job = jobs.fetch('tasks')
    assert_equal false, job.dig('strategy','fail-fast')
    assert_includes job['if'], '!cancelled()'
    refute_includes job['if'], 'workers.result'
    assert_includes job.dig('strategy','matrix','task'), 'needs.report.outputs.tasks'
    nested = load_yaml(job['uses'])['jobs']
    assert_equal 'read', nested['verify']['permissions']['contents']
    assert_equal 'verify', nested['deliver']['needs']
    assert_equal '${{ inputs.task_tip }}', nested['deliver']['steps'].last['env']['TASK_TIP']
    refute_match(/STATE_KEY|OPENAI_API_KEY/,nested['verify'].to_s)
    steps = nested['verify']['steps']
    checkout = steps.find { |step| step.dig('with', 'path') == 'project' }
    assert_equal false, checkout.dig('with','persist-credentials')
    assert_equal '${{ inputs.task_tip }}', checkout.dig('with','ref')
    build = steps.find { |step| step['id'] == 'checks' }
    assert_includes build['run'], 'git archive "$BASE"'
    assert_includes build['run'], 'repocrew detect'
    assert steps.any? { |step| step['run'] == 'repocrew verify-tree' }
    assert steps.any? { |step| step.dig('env','VERIFY') == '${{ inputs.verify }}' }
    assert_includes nested['deliver']['if'], "inputs.mode == 'codex'"
    assert_includes jobs['incomplete']['if'], 'needs.report.outputs.incomplete'
  end
end
