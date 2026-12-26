require_relative '../../../../test_helper'

class Tr8n::Api::V1::LanguageControllerTest < ActionController::TestCase

  def setup
    @translator = Tr8n::Translator.create!(user_id: 1, name: 'Mike', gender: 'male')
    @english    = Tr8n::Language.for('en-US')
    Tr8n::Config.init(@english.locale, @translator)

    # the test database is not rolled back between runs, so keep every label unique
    @label = "Api translate test #{Time.now.to_f}"
  end

  test 'guest user cannot register a key with a post' do
    with_api_routes do
      post :translate, label: @label, source: 'test'
    end

    assert_equal({'error' => 'You must be logged in to perform this operation'}, json_response)
    assert_nil Tr8n::TranslationKey.find_by_label(@label)
  end

  test 'guest user cannot register a key with a put' do
    with_api_routes do
      put :translate, phrases: [{label: @label}].to_json, source: 'test'
    end

    assert_equal({'error' => 'You must be logged in to perform this operation'}, json_response)
    assert_nil Tr8n::TranslationKey.find_by_label(@label)
  end

  test 'guest user can read a translation with a get' do
    Tr8n::TranslationKey.find_or_create(@label)

    with_api_routes do
      get :translate, label: @label, source: 'test'
    end

    assert_nil json_response['error']
    assert_equal @label, json_response['label']
  end

  test 'logged in user can register a key with a post' do
    login

    with_api_routes do
      post :translate, label: @label, source: 'test'
    end

    assert_nil json_response['error']
    assert_equal @label, json_response['label']
    assert_not_nil Tr8n::TranslationKey.find_by_label(@label)
  end

private

  def login
    @request.session[:tr8n_translator_id] = @translator.id
  end

  def json_response
    ActiveSupport::JSON.decode(@response.body)
  end

  # the routes of this plugin are drawn by the host application, so provide our own
  def with_api_routes
    with_routing do |set|
      set.draw do |map|
        map.connect 'tr8n/api/v1/language/:action', controller: 'tr8n/api/v1/language'
      end
      yield
    end
  end

end
