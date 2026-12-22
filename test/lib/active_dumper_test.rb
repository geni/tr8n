require 'test_helper'

# Tr8n::ActiveDumper exists to read a cached record that the **Rails 2.3** Geni app wrote.  While
# both apps are deployed they share one memcache, so either may have been the last to write any
# tr8n key; see lib/tr8n/active_dumper.rb for what went wrong before ._load existed here, and for
# why it must build the record with .instantiate rather than by setting @attributes directly.
class Tr8n::ActiveDumperTest < Tr8n::TestCase

  # The attributes Hash off a real 2.3-written tr8n_translation_sources payload: string keys, and
  # values as the raw column strings 2.3 keeps in @attributes rather than cast objects.
  PAYLOAD_2_3_ATTRIBUTES = {
    'id'                    => '15',
    'parent_id'             => nil,
    'source'                => 'nil',
    'created_at'            => '2020-10-15 15:10:15.14701',
    'updated_at'            => '2020-10-15 15:10:15.150368',
    'translation_domain_id' => nil,
    'completeness'          => '0',
    'name'                  => nil,
    'description'           => nil,
    'url'                   => nil,
    'key_count'             => '3',
  }.freeze

  test 'is installed on every cached model' do
    # The engine installs it over Tr8n::Config.models, the same list 2.3's init.rb walks.  It
    # cannot go on a base class: these models inherit the *host app's* ApplicationRecord.
    assert_equal [], Tr8n::Config.models.reject {|model| model.respond_to?(:_load) },
                 'every model 2.3 may have cached needs ._load'
  end

  test 'defines no #_dump, leaving ActiveRecord::Marshalling in charge of writing' do
    # Marshal prefers #marshal_dump over #_dump, so a dumper of our own would be dead weight at
    # format_version 7.1 -- and at 6.1 would write an AttributeSet that 2.3 cannot read at all.
    assert_not Tr8n::TranslationSource.new.respond_to?(:_dump)
    assert     Tr8n::TranslationSource.new.respond_to?(:marshal_dump)
  end

  test "reads a record the Rails 2.3 app cached" do
    record = Marshal.load(payload_2_3(Tr8n::TranslationSource, PAYLOAD_2_3_ATTRIBUTES))

    assert_instance_of Tr8n::TranslationSource, record

    # The point of the whole file: a real AttributeSet, not 2.3's plain Hash.  Set that Hash on
    # @attributes instead and Marshal.load *succeeds*, so memcache counts it as a hit, and the
    # record then raises "undefined method 'fetch_value' for an instance of Hash" on every
    # attribute read -- far from here, in whatever asked the cache for it.
    assert_kind_of ActiveModel::AttributeSet, record.instance_variable_get(:@attributes)

    # ...and the raw column strings are cast on the way in, exactly as a row off a SELECT is
    assert_equal 15,    record.id
    assert_equal 'nil', record.source
    assert_equal 3,     record.key_count
    assert_equal 0,     record.completeness
    assert_nil          record.parent_id
    assert_equal 'translation_source_nil', record.cache_key

    # A timestamp is deserialized the way the host app reads one off a row -- which zone that
    # lands in is the host app's ActiveRecord.default_timezone to decide, not ours, so assert
    # against that same type rather than against a wall clock.  Sub-second precision survives,
    # which is the part a round trip through the cache could plausibly drop.
    created_at = Tr8n::TranslationSource.type_for_attribute('created_at')
    assert_equal created_at.deserialize(PAYLOAD_2_3_ATTRIBUTES['created_at']), record.created_at
    assert_equal 147_010, record.created_at.usec
  end

  test 'reads a 2.3 payload as persisted, not as a new record' do
    record = Marshal.load(payload_2_3(Tr8n::TranslationSource, PAYLOAD_2_3_ATTRIBUTES))

    assert_not record.new_record?
    assert     record.persisted?
  end

  test 'honours a dumped new_record flag' do
    # Neither app caches an unsaved record, but 2.3 recorded the flag, so answering a persisted
    # record regardless would be a quiet lie.
    payload = payload_2_3(Tr8n::TranslationSource, PAYLOAD_2_3_ATTRIBUTES, :new_record => true)

    assert Marshal.load(payload).new_record?
  end

  test 'round-trips a live record through 2.3 format' do
    # Built from the record's own columns rather than a literal, so this keeps testing the real
    # contract as tr8n_translation_sources gains columns.
    source = Tr8n::TranslationSource.create!(:source => 'active_dumper_test')
    raw    = source.attributes_for_database.transform_values {|value| value&.to_s }

    record = Marshal.load(payload_2_3(Tr8n::TranslationSource, raw))

    assert_equal source.id,     record.id
    assert_equal source.source, record.source
  end

  test 'raises on a payload that is not 2.3 format, so the key is dropped' do
    # Memcache#unmarshal turns a raise into a deleted key and a cache miss, which is the correct
    # answer for anything this cannot read.  Answering a half-built record would not be.
    assert_raises(Tr8n::DumperException) do
      Marshal.load(payload_2_3(Tr8n::TranslationSource, nil, :raw_data => 'junk'))
    end

    assert_raises(Tr8n::DumperException) do
      Marshal.load(payload_2_3(Tr8n::TranslationSource, nil, :raw_data => {:attributes => {}}))
    end
  end

private

  # A TYPE_USERDEF payload for +klass+, the way the Rails 2.3 app's ActiveDumper#_dump writes one.
  #
  # It has to be assembled by hand: Rails 7.1's ActiveRecord::Marshalling::Methods#marshal_dump
  # outranks #_dump, so Marshal.dump here always emits TYPE_USERMARSHAL ('U:') no matter how
  # #_dump is defined, and undef'ing #marshal_dump to get round that leaves a tombstone that
  # remove_method will not lift.
  def payload_2_3(klass, attributes, new_record: false, raw_data: nil)
    inner = Marshal.dump(raw_data || {:attributes => attributes, :new_record => new_record})
    name  = klass.name.b

    "\x04\x08u".b + ':'.b + marshal_long(name.bytesize) + name +
      marshal_long(inner.bytesize) + inner
  end

  # A length the way marshal.c's w_long writes one: 1..122 goes out as the count plus 5, anything
  # longer as a count of bytes followed by those bytes, little-endian.
  def marshal_long(n)
    return "\x00".b      if n.zero?
    return (n + 5).chr.b if n.between?(1, 122)

    bytes = []
    while n > 0
      bytes << (n & 0xff)
      n >>= 8
    end

    (bytes.size.chr + bytes.pack('C*')).b
  end

end # class Tr8n::ActiveDumperTest
