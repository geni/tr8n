#--
# Copyright (c) 2010 Justin Balthrop, Geni Inc
#
# Permission is hereby granted, free of charge, to any person obtaining
# a copy of this software and associated documentation files (the
# "Software"), to deal in the Software without restriction, including
# without limitation the rights to use, copy, modify, merge, publish,
# distribute, sublicense, and/or sell copies of the Software, and to
# permit persons to whom the Software is furnished to do so, subject to
# the following conditions:
#
# The above copyright notice and this permission notice shall be
# included in all copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
# EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
# MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
# NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
# LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
# OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
# WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
#++

class Tr8n::DumperException < StandardError; end

# Reads a cached record that the **Rails 2.3 app** wrote, and does nothing else.  Installed on
# every Tr8n::Config.models class by the engine; see lib/tr8n/engine.rb for why it is installed
# there rather than on a base class.
#
# While the two Geni apps are deployed side by side they share one memcache -- same servers, no
# :namespace, same Tr8n::Cache version prefix -- so every tr8n cache key is in whichever format
# the app that last wrote it uses.  The 2.3 branch's init.rb extends these same model classes
# with its own ActiveDumper, which defines #_dump, so 2.3's payloads are TYPE_USERDEF ('u:') and
# Marshal hands them to ._load.  With no ._load to hand them to, every read of a 2.3-written key
# raised
#
#   TypeError: class Tr8n::TranslationSource needs to have method '_load'
#
# and Memcache#unmarshal logged it, deleted the key and reported a miss -- so the Rails 8 app
# refilled the key in its own format, 2.3 then failed to read *that* and refilled it back, and
# the two rewrote each other's keys forever.  Tr8n::Config.init runs on every request and every
# sweatshop task, and Tr8n::TranslationSource.fetch_source costs a SELECT, a COUNT and an
# update! per miss, so the churn was continuous in both apps.
#
# **A correct ._load is the whole point of this file, because an incorrect one is worse than
# none.**  2.3 dumps `@attributes` as the plain Hash of raw column values that 2.3 keeps there,
# and sets it straight back onto a `new` instance on the way in.  Do that on Rails 8 -- as 2.3's
# own ._load does, and as the Geni app's own ActiveDumper did before it was fenced off to 2.3 --
# and Marshal.load *succeeds*, handing back a record whose @attributes is a Hash where an
# ActiveModel::AttributeSet belongs.  Nothing raises until something reads an attribute:
#
#   Tr8n::TranslationSource#source  # => NoMethodError: undefined method 'fetch_value' for an
#                                   #    instance of Hash
#
# and because Marshal did not raise, the memcache gem counts it as a *hit* and keeps the key.
# .instantiate is the version-portable door instead: it takes exactly this shape -- a
# string-keyed Hash of database values -- and builds a real AttributeSet through
# build_from_database, the same path a row off a SELECT takes.  It also discriminates the STI
# class from the type column, which Marshal cannot do for us, and runs the after_find callbacks,
# which is what Rails' own #marshal_load does too.
#
# There is deliberately no #_dump.  Rails 7.1's ActiveRecord::Marshalling::Methods defines
# #marshal_dump and Marshal prefers it over #_dump, so a dumper here would be dead weight while
# ActiveRecord::Marshalling.format_version is 7.1 -- and would come back to life at 6.1 and write
# an AttributeSet into the shared cache, which 2.3 cannot read at all.  So Rails 8 keeps writing
# 'U:' payloads that 2.3 drops as a miss, and 2.3 keeps writing 'u:' payloads that this reads as
# a hit, which settles on 2.3 as the writer and ends the churn.  Retire this file with the 2.3
# app, along with the engine's install.
module Tr8n::ActiveDumper
  FORMAT_KEYS = [:attributes, :new_record].to_set

  def _load(str)
    data = Marshal.load(str)

    unless data.kind_of?(Hash) and data.keys.to_set == FORMAT_KEYS
      raise Tr8n::DumperException, 'invalid format'
    end

    record = instantiate(data[:attributes].stringify_keys)
    # A cached new record is not a thing either app writes, but 2.3 recorded the flag, so honour
    # it rather than silently answering a persisted record.
    record.instance_variable_set(:@new_record, true) if data[:new_record]
    record
  end
end
