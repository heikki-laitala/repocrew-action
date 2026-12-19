require 'yaml'
require 'minitest/autorun'

class HillWorkflow < Minitest::Test
  def read(path)
    YAML.respond_to?(:unsafe_load_file) ? YAML.unsafe_load_file(path) : YAML.load_file(path)
  end

  def test_settings_are_scoped_to_initialization
    w = read('.github/workflows/run.yml')
    inputs = (w['on'] || w[true])['workflow_call']['inputs']
    assert_equal 'factory', inputs.dig('strategy', 'default')
    assert_equal 'minimize', inputs.dig('direction', 'default')
    assert_equal 3, inputs.dig('patience', 'default')
    w['jobs'].each_value do |job|
      job.fetch('steps', []).each do |step|
        env = step.fetch('env', {})
        if step['run'] == 'repocrew start'
          %w[strategy direction patience].each { |k| assert_includes env.fetch(k.upcase), "inputs."+k }
          if env['MODE'] == 'codex'
            %w[benchmark benchmark_image editable].each { |k| assert_includes env.fetch(k.upcase), "inputs."+k }
          end
        else
          refute env.key?('BENCHMARK')
        end
      end
    end
  end

  def test_examples_keep_scoring_out_of_dispatch
    %w[examples/repocrew-hill.yml examples/private-goal.yml].each do |file|
      w = read(file)
      fields = (w['on'] || w[true])['workflow_dispatch']['inputs']
      assert_nil fields['strategy'] if file.include?('hill')
      args = w['jobs']['factory']['with']
      %w[benchmark benchmark_image editable].each do |name|
        refute fields.key?(name)
        assert_includes args.fetch(name), "vars.REPOCREW_#{name.upcase}"
      end
      assert_includes args['patience'], 'fromJSON'
    end
  end

  def test_factory_inputs
    w = read('examples/repocrew.yml')
    fields = (w['on'] || w[true])['workflow_dispatch']['inputs']
    assert_equal 'goal', fields.keys.first
    assert_empty fields.keys & %w[direction patience strategy]
    assert_equal 'factory', w.dig('jobs','factory','with','strategy')
    assert_equal 'hill-climb', read('examples/repocrew-hill.yml').dig('jobs','factory','with','strategy')
  end

  def test_workers_do_not_wait_for_a_failed_evaluator
    w = read('.github/workflows/run.yml')
    assert_equal "${{ inputs.strategy == 'hill-climb' }}", w.dig('jobs','workers','strategy','fail-fast')
    assert_includes File.read('.github/workflows/smoke.yml'), 'ruby test/hill.rb'
  end
end
