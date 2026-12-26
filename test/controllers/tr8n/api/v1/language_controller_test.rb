require 'test_helper'

class Tr8n::Api::V1::LanguageControllerTest < Tr8n::ControllerTest

  LABEL = 'Api translate test'

  test 'guest user cannot register a key with a put' do
    put :translate, params: {label: LABEL, source: 'test'}

    assert_equal({'error' => 'You must be logged in to perform this operation'}, json_response)
    assert_nil Tr8n::TranslationKey.find_by_label(LABEL)
  end

  test 'guest user cannot register keys with a put of phrases' do
    put :translate, params: {phrases: [{label: LABEL}].to_json, source: 'test'}

    assert_equal({'error' => 'You must be logged in to perform this operation'}, json_response)
    assert_nil Tr8n::TranslationKey.find_by_label(LABEL)
  end

  test 'guest user can read a translation with a get' do
    Tr8n::TranslationKey.find_or_create(LABEL)

    get :translate, params: {label: LABEL, source: 'test'}

    assert_nil json_response['error']
    assert_equal LABEL, json_response['label']
  end

  test 'logged in user can register a key with a put' do
    login!

    put :translate, params: {label: LABEL, source: 'test'}

    assert_nil json_response['error']
    assert_equal LABEL, json_response['label']
    assert_not_nil Tr8n::TranslationKey.find_by_label(LABEL)
  end

private

  def json_response
    ActiveSupport::JSON.decode(@response.body)
  end

end
