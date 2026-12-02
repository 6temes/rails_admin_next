# frozen_string_literal: true

require "spec_helper"

RSpec.describe RailsAdminNext::Config::HasFields do
  it "shows hidden fields when added through the DSL" do
    expect(RailsAdminNext.config(Team).fields.detect { |f| f.name == :division_id }).not_to be_visible

    RailsAdminNext.config do |config|
      config.model Team do
        field :division_id
      end
    end

    expect(RailsAdminNext.config(Team).fields.detect { |f| f.name == :division_id }).to be_visible
  end

  it "does not set visibility for fields with bindings" do
    RailsAdminNext.config do |config|
      config.model Team do
        field :division do
          visible do
            bindings[:controller].current_user.email == "test@email.com"
          end
        end
      end
    end
    expect { RailsAdminNext.config(Team).fields.detect { |f| f.name == :division } }.not_to raise_error
    expect { RailsAdminNext.config(Team).fields.detect { |f| f.name == :division }.visible? }.to raise_error(/undefined method [`']\[\]' for nil/)
  end

  it "keeps a visible block when the field is declared again" do
    RailsAdminNext.config do |config|
      config.model Team do
        field :name do
          visible { false }
        end
        field :name
      end
    end
    expect(RailsAdminNext.config(Team).fields.detect { |f| f.name == :name }).not_to be_visible
  end

  it "declares a field whose name ends in a question mark more than once" do
    RailsAdminNext.config do |config|
      config.model Team do
        field :admin?
        field :admin?
      end
    end
    expect(RailsAdminNext.config(Team).fields.detect { |f| f.name == :admin? }).to be_visible
  end

  it "assigns properties to new one on overriding existing field" do
    RailsAdminNext.config do |config|
      config.model Team do
        field :players, :has_and_belongs_to_many_association
      end
    end
    expect(RailsAdminNext.config(Team).fields.detect { |f| f.name == :players }.properties).not_to be_nil
  end

  it "keeps a field's place in a section when its type is overridden" do
    RailsAdminNext.config do |config|
      config.model Team do
        include_fields :name, :manager, :division_id
        edit do
          field :name
          field :manager, :enum do
            enum { %w[A B] }
          end
          field :division_id
        end
      end
    end

    expect(RailsAdminNext.config(Team).edit.visible_fields.map(&:name)).to eq %i[name manager division_id]
  end

  it "keeps an included field when configure overrides its type" do
    RailsAdminNext.config do |config|
      config.model Team do
        include_fields :name, :manager, :founded
        configure :manager, :enum do
          enum { %w[A B] }
        end
      end
    end

    expect(RailsAdminNext.config(Team).edit.visible_fields.map(&:name)).to eq %i[name manager founded]
  end

  describe "#configure" do
    it "does not change the order of existing fields, if some field types of them are changed" do
      original_fields_order = RailsAdminNext.config(Team).fields.map(&:name)

      RailsAdminNext.config do |config|
        config.model Team do
          configure :players, :enum do
            enum { [] }
          end

          configure :revenue, :integer
        end
      end

      expect(RailsAdminNext.config(Team).fields.map(&:name)).to eql(original_fields_order)
    end

    it "allows passing multiple fields to share the same configuration" do
      target_field_names = %i[players revenue]

      original_config = RailsAdminNext.config(Team).fields.select { |field| target_field_names.include?(field.name) }
      original_config.each { |field| expect(field).to be_visible }

      RailsAdminNext.config do |config|
        config.model Team do
          configure target_field_names do
            visible false
          end
        end
      end

      updated_config = RailsAdminNext.config(Team).fields.select { |field| target_field_names.include?(field.name) }
      updated_config.each { |field| expect(field).to_not be_visible }
    end
  end

  describe "#_fields" do
    let(:config) { RailsAdminNext.config(Team) }
    before do
      RailsAdminNext.config(Team) do
        field :id
        field :wins, :boolean
      end
    end

    it "does not cause FrozenError by changing exiting field's type" do
      # Reference the fields for readonly
      config.edit.send(:_fields, true)

      RailsAdminNext.config(Team) do
        field :wins, :integer
      end
      expect(config.fields.map(&:name)).to match_array %i[id wins]
    end
  end
end
