# frozen_string_literal: true

require 'active_record/typed_store/dsl'
require 'active_record/typed_store/behavior'
require 'active_record/typed_store/type'
require 'active_record/typed_store/typed_hash'
require 'active_record/typed_store/identity_coder'

module ActiveRecord::TypedStore
  module Extension
    def typed_store(store_attribute, options = {}, &block)
      unless self < Behavior
        include Behavior
        class_attribute :typed_stores, :store_accessors, instance_accessor: false
      end

      store_options = options.slice(:prefix, :suffix)
      dsl = DSL.new(store_attribute, options, &block)
      self.typed_stores = (self.typed_stores || {}).merge(store_attribute => dsl)
      self.store_accessors = typed_stores.each_value.flat_map { |d| d.accessors.values }.map { |a| -a.to_s }.to_set

      typed_klass = TypedHash.create(dsl.fields.values)
      const_set("#{store_attribute}_hash".camelize, typed_klass)

      properties = extract_attribute_properties(store_attribute)
      if ActiveRecord.version >= Gem::Version.new('7.2.0.alpha')
        decorate_attributes([store_attribute]) do |name, subtype|
          subtype = subtype.subtype if subtype.is_a?(Type)
          Type.new(typed_klass, dsl.coder, subtype, properties: properties)
        end
      elsif ActiveRecord.version >= Gem::Version.new('6.1.0.alpha')
        attribute(store_attribute) do |subtype|
          subtype = subtype.subtype if subtype.is_a?(Type)
          Type.new(typed_klass, dsl.coder, subtype, properties: properties)
        end
      else
        decorate_attribute_type(store_attribute, :typed_store) do |subtype|
          Type.new(typed_klass, dsl.coder, subtype, properties: properties)
        end
      end
      store_accessor(store_attribute, dsl.accessors.keys, **store_options)

      dsl.accessors.each do |accessor_name, accessor_key|
        define_method("#{accessor_key}_changed?") do
          attribute_changed?(store_attribute) &&
            read_attribute(store_attribute)[accessor_name] != attribute_was(store_attribute)[accessor_name]
        end

        define_method("#{accessor_key}_was") do
          attribute_was(store_attribute)[accessor_name]
        end

        define_method("restore_#{accessor_key}!") do
          send("#{accessor_key}=", send("#{accessor_name}_was"))
        end
      end
    end

    def extract_attribute_properties(store_attribute)
      parent = self.ancestors.first
      column_info = parent.columns_hash if parent.superclass == ActiveRecord::Base
      attribute_def = column_info[store_attribute.to_s]
      { null: attribute_def.null, default: attribute_def.default }
    rescue StandardError => e
      {}
    end
  end

end
